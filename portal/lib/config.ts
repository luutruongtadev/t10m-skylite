import 'server-only';
import { cookies } from 'next/headers';

const VM_COOKIE = 'skylite_vm';
const DESKTOP_COOKIE = 'skylite_desktop';
const MAX_AGE = 60 * 60 * 24 * 365;

// The ID becomes part of a CloudFly URL, so nothing but a plain identifier is accepted.
export function isInstanceId(value: string): boolean {
  return /^[A-Za-z0-9][A-Za-z0-9-]{0,63}$/.test(value);
}

/** The address in a normal form, or null if the portal should not link to it. */
export function parseDesktopUrl(value: string): string | null {
  if (!URL.canParse(value)) return null;
  const url = new URL(value);
  const local = url.hostname === 'localhost' || url.hostname === '127.0.0.1';
  return url.protocol === 'https:' || (url.protocol === 'http:' && local) ? url.href : null;
}

/** What this browser saved, else what the environment variables say. */
export async function getConfig(): Promise<{ instanceId: string | null; desktopUrl: string | null }> {
  const jar = await cookies();
  const id = jar.get(VM_COOKIE)?.value || process.env.CLOUDFLY_INSTANCE_ID?.trim() || '';
  const url = jar.get(DESKTOP_COOKIE)?.value || process.env.DESKTOP_URL?.trim() || '';
  return { instanceId: isInstanceId(id) ? id : null, desktopUrl: parseDesktopUrl(url) };
}

export async function saveConfig(instanceId: string, desktopUrl: string | null): Promise<void> {
  const jar = await cookies();
  const options = {
    httpOnly: true,
    secure: process.env.NODE_ENV === 'production',
    sameSite: 'lax',
    path: '/',
    maxAge: MAX_AGE,
  } as const;
  jar.set(VM_COOKIE, instanceId, options);
  if (desktopUrl) jar.set(DESKTOP_COOKIE, desktopUrl, options);
  else jar.delete(DESKTOP_COOKIE);
}
