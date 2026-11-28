import { connect } from 'node:net';

export type ScanVerdict = 'clean' | 'rejected' | 'unavailable';

export function scanDocument(content: Buffer): Promise<ScanVerdict> {
  const host = process.env.M6_CLAMAV_HOST;
  const port = Number(process.env.M6_CLAMAV_PORT ?? '3310');
  if (!(host === '127.0.0.1' || (host === 'clamav' && process.env.INDEX_CONTAINER === '1')) ||
      !Number.isInteger(port) || port < 1 || port > 65535) return Promise.resolve('unavailable');

  return new Promise(resolve => {
    const socket = connect({ host, port });
    let reply = '';
    const finish = (verdict: ScanVerdict) => {
      socket.destroy();
      resolve(verdict);
    };
    const deadline = setTimeout(() => finish('unavailable'), 6_000);
    socket.once('close', () => { clearTimeout(deadline); resolve('unavailable'); });
    socket.once('error', () => finish('unavailable'));
    socket.once('connect', () => {
      socket.write('zINSTREAM\0');
      for (let offset = 0; offset < content.length; offset += 64 * 1024) {
        const bytes = content.subarray(offset, offset + 64 * 1024);
        const size = Buffer.alloc(4);
        size.writeUInt32BE(bytes.length);
        socket.write(size);
        socket.write(bytes);
      }
      socket.write(Buffer.alloc(4));
    });
    socket.on('data', (chunk: Buffer) => {
      reply += chunk.toString('utf8');
      if (reply.length > 1024) return finish('unavailable');
      if (!reply.endsWith('\0')) return;
      if (reply === 'stream: OK\0') return finish('clean');
      if (/^stream: [^\r\n\0]+ FOUND\0$/.test(reply)) return finish('rejected');
      finish('unavailable');
    });
  });
}
