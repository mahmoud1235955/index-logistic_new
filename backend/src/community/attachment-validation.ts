import { createHmac, timingSafeEqual } from 'node:crypto';
import sharp from 'sharp';
import { fromBuffer, type Entry, type ZipFile } from 'yauzl';
import { scanDocument } from '../evidence/clamav';
import { privateKey } from '../identity/private-content';
import { fail } from '../identity/security';

const mib = 1024 * 1024;
export const uploadLimit = 10 * mib;
const images = { 'image/jpeg': 'jpeg', 'image/png': 'png', 'image/webp': 'webp' } as const;
const office = {
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document':
    ['word/document.xml', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml'],
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet':
    ['xl/workbook.xml', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml'],
} as const;

function reject(): never { return fail(400, 'ATTACHMENT_UNSAFE'); }

function signature(bytes: Buffer, format: string) {
  if (format === 'jpeg') return bytes.subarray(0, 3).equals(Buffer.from('ffd8ff', 'hex'));
  if (format === 'png') return bytes.subarray(0, 8).equals(Buffer.from('89504e470d0a1a0a', 'hex'));
  return bytes.length >= 12 && bytes.toString('ascii', 0, 4) === 'RIFF' &&
    bytes.readUInt32LE(4) === bytes.length - 8 && bytes.toString('ascii', 8, 12) === 'WEBP';
}

export async function validateAttachment(bytes: Buffer, mime: string, isPublic: boolean) {
  const format = Object.hasOwn(images, mime) ? images[mime as keyof typeof images] : undefined;
  if (!bytes.length || bytes.length > (format ? 5 * mib : uploadLimit)) fail(413, 'ATTACHMENT_SIZE');
  if (format) {
    if (!signature(bytes, format)) reject();
    try {
      const image = sharp(bytes, { limitInputPixels: 12_000_000, failOn: 'warning' });
      const metadata = await image.metadata();
      if (metadata.format !== format || (metadata.pages ?? 1) !== 1) reject();
      const cleaned = await image.rotate().toFormat(format).toBuffer();
      if (cleaned.length > 5 * mib) fail(413, 'ATTACHMENT_SIZE');
      return cleaned;
    } catch { return reject(); }
  }
  if (isPublic) reject();
  if (mime === 'application/pdf') {
    const data = bytes.toString('latin1').replace(/#([a-f0-9]{2})/gi, (_, value: string) => String.fromCharCode(parseInt(value, 16)));
    if (!/^%PDF-[12]\.\d[\r\n]/.test(data) || !/%%EOF\s*$/.test(data) ||
        /\/(?:Encrypt|JavaScript|JS|Launch|EmbeddedFile|RichMedia|OpenAction|AA|XFA|ObjStm|AcroForm|URI|SubmitForm|GoToR|Filespec)\b/i.test(data)) reject();
    return bytes;
  }
  if (!Object.hasOwn(office, mime)) return reject();
  await checkOffice(bytes, office[mime as keyof typeof office]);
  return bytes;
}

async function checkOffice(bytes: Buffer, [mainPart, contentType]: readonly [string, string]) {
  if (!bytes.subarray(0, 4).equals(Buffer.from('504b0304', 'hex'))) reject();
  const zip = await new Promise<ZipFile>((resolve, rejectZip) =>
    fromBuffer(bytes, { lazyEntries: true, strictFileNames: true }, (error, value) =>
      error ? rejectZip(error) : resolve(value))).catch(reject);
  await new Promise<void>((resolve, rejectZip) => {
    const seen = new Set<string>();
    let total = 0;
    let expectedType = false;
    const invalid = () => { zip.close(); rejectZip(new Error('Unsafe office package')); };
    zip.on('error', invalid);
    zip.on('end', () => seen.has(mainPart.toLowerCase()) && expectedType ? resolve() : invalid());
    zip.on('entry', (entry: Entry) => {
      const name = entry.fileName.toLowerCase();
      total += entry.uncompressedSize;
      if (seen.has(name) || seen.size >= 512 || total > 32 * mib || entry.isEncrypted() ||
          (entry.compressionMethod !== 0 && entry.compressionMethod !== 8) ||
          !/^(?:\[content_types\]\.xml|_rels\/|docprops\/|word\/|xl\/)/.test(name) ||
          /(?:vba|activex|embeddings|externalLinks|customui)/i.test(name) ||
          !/(?:\.(?:xml|rels|png|jpeg|jpg|webp)|\/)$/i.test(name)) return invalid();
      seen.add(name);
      if (!/\.(?:xml|rels)$/.test(name)) { zip.readEntry(); return; }
      zip.openReadStream(entry, (error, stream) => {
        if (error || !stream) { invalid(); return; }
        const chunks: Buffer[] = [];
        stream.on('error', invalid);
        stream.on('data', (chunk: Buffer) => chunks.push(chunk));
        stream.on('end', () => {
          const xml = Buffer.concat(chunks).toString('utf8');
          if (/\u0000|<!DOCTYPE|<!ENTITY|macroEnabled|TargetMode\s*=|&#|<\/?(?:[\w.-]+:)?(?:oleObject|altChunk|externalReference|f|fldSimple|instrText)\b/i.test(xml)) return invalid();
          if (name === '[content_types].xml') {
            expectedType = (xml.match(/<Override\b[^>]*>/g) ?? []).some(tag =>
              tag.includes(`PartName="/${mainPart}"`) && tag.includes(`ContentType="${contentType}"`));
          }
          zip.readEntry();
        });
      });
    });
    zip.readEntry();
  }).catch(reject);
}

let scans = 0;
export async function prepareAttachment(bytes: Buffer, mime: string, isPublic: boolean) {
  if (scans >= 2) fail(429, 'ATTACHMENT_SCANNER_BUSY');
  scans++;
  try {
    const clean = await validateAttachment(bytes, mime, isPublic);
    for (const candidate of clean === bytes ? [bytes] : [bytes, clean]) {
      const result = await scanDocument(candidate);
      if (result === 'unavailable') fail(503, 'ATTACHMENT_SCANNER_UNAVAILABLE');
      if (result !== 'clean') reject();
    }
    return clean;
  } finally { scans--; }
}

export function attachmentToken(id: string, viewer: string | undefined, expires: number) {
  return createHmac('sha256', privateKey()).update(JSON.stringify(['community-media', id, viewer, expires])).digest('hex');
}

export function verifyAttachmentToken(id: string, viewer: string | undefined, expires: number, token: string) {
  if (!Number.isSafeInteger(expires) || expires <= Date.now() || expires > Date.now() + 120_000 ||
      !/^[a-f0-9]{64}$/.test(token) ||
      !timingSafeEqual(Buffer.from(token, 'hex'), Buffer.from(attachmentToken(id, viewer, expires), 'hex'))) {
    fail(404, 'ATTACHMENT_UNAVAILABLE');
  }
}
