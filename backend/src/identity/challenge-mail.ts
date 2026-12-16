import { readFile } from 'node:fs/promises';
import { functionalMailbox } from '../config';

type Message = { to: string; subject: string; text: string };

export async function sendLocalChallenge(message: Message, transport = fetch) {
  const port = Number(process.env.MAILPIT_PORT ?? '8025');
  const mailbox = functionalMailbox() ? 'http://mail:8025' : `http://127.0.0.1:${port}`;
  const body = JSON.stringify({ From: { Email: 'auth@index-logistics.test' }, To: [{ Email: message.to }],
    Subject: message.subject, Text: message.text });
  // A timed-out acknowledgement may still have delivered the original
  // message. Retry only locally and reuse exactly the same challenge.
  for (const timeout of [3000, 4500]) {
    const delivery = await transport(`${mailbox}/api/v1/send`, {
      method: 'POST', headers: { 'Content-Type': 'application/json' }, redirect: 'error',
      signal: AbortSignal.timeout(timeout), body,
    }).catch(() => null);
    if (delivery?.ok) {
      const acknowledgement = await delivery.json().catch(() => null) as { ID?: unknown } | null;
      if (typeof acknowledgement?.ID === 'string' && acknowledgement.ID.trim()) return;
    } else if (delivery && delivery.status !== 429 && delivery.status < 500) {
      break;
    }
  }
  throw new Error('Mailbox did not acknowledge acceptance');
}

export async function productionChallengeDelivery(env: NodeJS.ProcessEnv, transport = fetch) {
  const endpoint = URL.parse(env.M6_MAIL_ENDPOINT ?? '');
  const sender = env.M6_MAIL_FROM;
  if (!endpoint || endpoint.protocol !== 'https:' || endpoint.username || endpoint.password ||
      endpoint.search || endpoint.hash || !sender || !/^[^\s@<>]+@[^\s@<>]+\.[^\s@<>]+$/.test(sender) ||
      !env.M6_MAIL_TOKEN_FILE) throw new Error('Production email relay is unconfigured');
  const token = (await readFile(env.M6_MAIL_TOKEN_FILE, 'utf8')).trim();
  if (!/^[A-Za-z0-9._~+/=-]{20,512}$/.test(token)) throw new Error('Production email relay is unconfigured');
  const resend = endpoint.href === 'https://api.resend.com/emails';
  return async (message: Message, deliveryId: string) => {
    const response = await transport(endpoint, {
      method: 'POST', headers: { authorization: 'Bearer ' + token, 'content-type': 'application/json', 'idempotency-key': deliveryId },
      redirect: 'error', signal: AbortSignal.timeout(5000),
      body: JSON.stringify({ from: sender, ...message, to: resend ? [message.to] : message.to }),
    });
    if (!response.ok) throw new Error('Production email relay rejected the message');
    const result = await response.json() as { messageId?: unknown; id?: unknown };
    const acknowledgement = resend ? result.id : result.messageId;
    if (typeof acknowledgement !== 'string' || acknowledgement.trim() === '') {
      throw new Error('Production email relay did not acknowledge acceptance');
    }
  };
}
