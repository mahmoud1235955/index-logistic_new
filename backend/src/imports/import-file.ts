import { extname } from 'node:path';
import { parse as readCsv } from 'csv-parse/sync';
import { fromBuffer, type Entry, type ZipFile } from 'yauzl';
import { fail } from '../identity/security';

export const fileLimit = 1024 * 1024;
const xlsxExpandedLimit = 6 * 1024 * 1024;
const maxRows = 200;
const maxColumns = 30;

function openZip(bytes: Buffer): Promise<ZipFile> {
  return new Promise((resolve, reject) => fromBuffer(bytes, {
    lazyEntries: true, validateEntrySizes: true, strictFileNames: true,
  }, (error, zip) => error ? reject(error) : resolve(zip)));
}

async function scanWorkbook(bytes: Buffer) {
  const zip = await openZip(bytes);
  let total = 0;
  let sheets = 0;
  const entries = new Set<string>();
  try {
    await new Promise<void>((resolve, reject) => {
      zip.on('error', reject);
      zip.on('end', resolve);
      zip.on('entry', (entry: Entry) => {
        void inspect(entry).then(() => zip.readEntry(), reject);
      });
      zip.readEntry();
      async function inspect(entry: Entry) {
        total += entry.uncompressedSize;
        const key = entry.fileName;
        if (total > xlsxExpandedLimit || entries.size >= 100 || entries.has(key) ||
            !/^(?:\[Content_Types\]\.xml|(?:xl|_rels|docProps)\/[A-Za-z0-9_./-]+)$/.test(key) ||
            /externalLinks|connections|embeddings|activeX|macrosheets|vbaProject|\.bin$/i.test(key)) {
          throw new Error('Unsupported workbook part');
        }
        entries.add(key);
        const worksheet = /^xl\/worksheets\/[^/]+\.xml$/i.test(key);
        if (worksheet) sheets++;
        if (key.endsWith('/')) return;
        const stream = await new Promise<NodeJS.ReadableStream>((resolveStream, rejectStream) =>
          zip.openReadStream(entry, (error, value) => error ? rejectStream(error) : resolveStream(value)));
        const chunks: Buffer[] = [];
        for await (const chunk of stream) chunks.push(Buffer.from(chunk));
        if (!/\.(xml|rels)$/i.test(key)) return;
        const xml = new TextDecoder('utf-8', { fatal: true }).decode(Buffer.concat(chunks));
        if (/<!DOCTYPE|<!ENTITY|TargetMode\s*=\s*["']External|macroEnabled/i.test(xml) ||
            (worksheet && /<(?:[\w.-]+:)?f(?=[\s/>])/i.test(xml))) {
          throw new Error('Active workbook content is unsupported');
        }
        if (worksheet) {
          for (const [tag] of xml.matchAll(/<(?:[\w.-]+:)?c(?=[\s/>])[^>]*>/gi)) {
            const address = /\br\s*=\s*["']([A-Z]{1,3})([1-9]\d*)["']/.exec(tag);
            const column = [...(address?.[1] ?? '')].reduce((value, letter) => value * 26 + letter.charCodeAt(0) - 64, 0);
            if (!address || column > maxColumns || Number(address[2]) > maxRows + 1) {
              throw new Error('Cell outside supported range');
            }
          }
        }
      }
    });
  } finally {
    zip.close();
  }
  if (sheets !== 1 || !entries.has('xl/workbook.xml') || !entries.has('[Content_Types].xml')) {
    throw new Error('Expected a single-sheet XLSX workbook');
  }
}

export async function readImportFile(file: Express.Multer.File | undefined, textColumns: string[] = []) {
  if (!file?.buffer?.length || file.buffer.length > fileLimit) fail(400, 'INVALID_IMPORT_FILE');
  // The name is display-only and is never used as a filesystem path.
  const name = (file.originalname.split(/[\\/]/).at(-1) ?? '').normalize('NFKC');
  const extension = extname(name).toLowerCase();
  if (!name || name.length > 150 || /[\p{Cc}\p{Cf}]/u.test(name) ||
      !['.csv', '.xlsx'].includes(extension)) fail(400, 'INVALID_IMPORT_FILE');
  let cells: unknown[][];
  try {
    if (extension === '.xlsx') {
      if (!file.buffer.subarray(0, 4).equals(Buffer.from([80, 75, 3, 4]))) throw new Error('Not ZIP');
      await scanWorkbook(file.buffer);
      const { default: readXlsxFile } = await import('read-excel-file/node');
      cells = await readXlsxFile(file.buffer);
    } else {
      const text = new TextDecoder('utf-8', { fatal: true }).decode(file.buffer);
      if (/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/.test(text)) throw new Error('Binary CSV');
      cells = readCsv(text, { bom: true, max_record_size: 16000, relax_column_count: false, to: maxRows + 2 });
    }
  } catch {
    fail(400, 'INVALID_IMPORT_CONTENT');
  }
  if (cells.length < 2 || cells.length > maxRows + 1 ||
      cells[0].length === 0 || cells[0].length > maxColumns ||
      cells.some(row => row.length > cells[0].length)) fail(400, 'IMPORT_LIMIT_OR_EMPTY');
  for (const column of textColumns) {
    const index = cells[0].findIndex(value => typeof value === 'string' && value.trim() === column);
    if (index >= 0 && cells.slice(1).some(row => row[index] != null && typeof row[index] !== 'string')) {
      fail(400, 'IMPORT_TEXT_CELL_REQUIRED');
    }
  }
  const rows = cells.map(row => Array.from({ length: cells[0].length }, (_, index) => {
    const value = row[index];
    return value instanceof Date ? value.toISOString().slice(0, 10) : String(value ?? '');
  }));
  if (rows.some(row => row.some(value => value.length > 512 || /\u0000/.test(value)))) {
    fail(400, 'IMPORT_CELL_LIMIT');
  }
  const headers = rows.shift()!.map(header => header.trim());
  if (headers.some(header => !header || header.length > 120) || new Set(headers.map(h => h.toLowerCase())).size !== headers.length) {
    fail(400, 'INVALID_IMPORT_HEADERS');
  }
  if (!rows.some(row => row.some(value => value.trim()))) fail(400, 'IMPORT_LIMIT_OR_EMPTY');
  return { name, headers, rows };
}
