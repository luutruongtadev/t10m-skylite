import 'server-only';
import { createHash, createHmac, timingSafeEqual } from 'node:crypto';
import { cookies } from 'next/headers';

const COOKIE = 'skylite_session';
const MAX_AGE = 60 * 60 * 24 * 7;
const MIN_PASSWORD_LENGTH = 16;

function password(): string {
  const value = process.env.PORTAL_PASSWORD ?? '';
  // Nothing here limits login attempts, so the password itself has to be unguessable.
  if (value.length < MIN_PASSWORD_LENGTH) {
    throw new Error(`PORTAL_PASSWORD must be set to at least ${MIN_PASSWORD_LENGTH} characters`);
  }
  return value;
}

function safeEqual(a: string, b: string): boolean {
  const hash = (s: string) => createHash('sha256').update(s).digest();
  return timingSafeEqual(hash(a), hash(b));
}

// Signed with the password, so changing the password ends every session.
function sign(expires: string): string {
  return createHmac('sha256', password()).update(`skylite-session:${expires}`).digest('base64url');
}

export function checkPassword(input: string): boolean {
  return safeEqual(input, password());
}

export async function createSession(): Promise<void> {
  const expires = String(Math.floor(Date.now() / 1000) + MAX_AGE);
  (await cookies()).set(COOKIE, `${expires}.${sign(expires)}`, {
    httpOnly: true,
    secure: process.env.NODE_ENV === 'production',
    sameSite: 'lax',
    path: '/',
    maxAge: MAX_AGE,
  });
}

export async function deleteSession(): Promise<void> {
  (await cookies()).delete(COOKIE);
}

export async function isLoggedIn(): Promise<boolean> {
  const [expires, signature] = ((await cookies()).get(COOKIE)?.value ?? '').split('.');
  if (!expires || !signature) return false;
  return safeEqual(signature, sign(expires)) && Number(expires) > Date.now() / 1000;
}
