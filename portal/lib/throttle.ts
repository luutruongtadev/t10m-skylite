import 'server-only';
import { headers } from 'next/headers';

const MAX_ATTEMPTS = 5;
const WINDOW = 15 * 60_000;
const MAX_CLIENTS = 10_000;

// Kept in this server instance's memory. Vercel may run several and restarts them, so
// this slows guessing down rather than stopping it; the long password does the rest.
const attempts = new Map<string, { count: number; until: number }>();

/** The caller's address. An IPv6 caller usually owns a whole /64, so that counts as one. */
async function client(): Promise<string> {
  // Vercel sets this header itself, so a caller cannot forge it there.
  const ip = (await headers()).get('x-real-ip')?.trim() || 'unknown';
  if (!ip.includes(':') || ip.includes('.')) return ip;
  const [head, tail] = ip.split('::');
  const groups = head ? head.split(':') : [];
  if (tail !== undefined) {
    const rest = tail ? tail.split(':') : [];
    while (groups.length + rest.length < 8) groups.push('0');
    groups.push(...rest);
  }
  return groups.slice(0, 4).map((group) => parseInt(group, 16).toString(16)).join(':');
}

/** Counts a login attempt. Returns the minutes to wait when there were too many, else null. */
export async function countAttempt(): Promise<number | null> {
  const key = await client();
  const now = Date.now();
  let entry = attempts.get(key);
  if (!entry || entry.until <= now) {
    if (attempts.size >= MAX_CLIENTS) {
      for (const [k, v] of attempts) if (v.until <= now) attempts.delete(k);
      if (attempts.size >= MAX_CLIENTS) attempts.delete(attempts.keys().next().value!);
    }
    entry = { count: 0, until: now + WINDOW };
    attempts.set(key, entry);
  }
  if (entry.count >= MAX_ATTEMPTS) return Math.ceil((entry.until - now) / 60_000);
  entry.count += 1;
  return null;
}

export async function clearAttempts(): Promise<void> {
  attempts.delete(await client());
}
