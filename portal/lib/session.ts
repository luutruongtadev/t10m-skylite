import 'server-only';
import { createHash, createHmac, timingSafeEqual } from 'node:crypto';
import { cookies } from 'next/headers';

const COOKIE = 'skylite_session';
const MAX_AGE = 60 * 60 * 24 * 7;
const MIN_PASSWORD_LENGTH = 16;

const configuredPassword = () => process.env.PORTAL_PASSWORD?.trim() ?? '';

/** Why nobody can log in, or null when the password is set up properly. */
export function passwordProblem(): string | null {
  const { length } = configuredPassword();
  if (length === 0) return 'Chưa đặt biến PORTAL_PASSWORD trên Vercel. Thêm biến rồi Redeploy.';
  // The limit on login attempts is only best effort, so the password has to be unguessable.
  if (length < MIN_PASSWORD_LENGTH) {
    return `PORTAL_PASSWORD phải có ít nhất ${MIN_PASSWORD_LENGTH} ký tự. Sửa trên Vercel rồi Redeploy.`;
  }
  return null;
}

function password(): string {
  const problem = passwordProblem();
  if (problem) throw new Error(problem);
  return configuredPassword();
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
  return safeEqual(input.trim(), password());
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
  // Read the cookie before anything can return: that is what keeps the page from being
  // prerendered at build time, when the password may not be set yet.
  const [expires, signature] = ((await cookies()).get(COOKIE)?.value ?? '').split('.');
  if (passwordProblem()) return false;
  if (!expires || !signature) return false;
  return safeEqual(signature, sign(expires)) && Number(expires) > Date.now() / 1000;
}
