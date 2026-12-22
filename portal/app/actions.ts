'use server';
import { redirect } from 'next/navigation';
import { isInstanceId, parseDesktopUrl, saveConfig } from '@/lib/config';
import { checkPassword, createSession, deleteSession, isLoggedIn, passwordProblem } from '@/lib/session';
import { clearAttempts, countAttempt } from '@/lib/throttle';

export async function login(_previous: string | null, form: FormData): Promise<string | null> {
  const problem = passwordProblem();
  if (problem) return problem;
  const wait = await countAttempt();
  if (wait !== null) return `Thử sai quá nhiều lần. Đợi ${wait} phút rồi thử lại.`;
  if (!checkPassword(String(form.get('password') ?? ''))) return 'Sai mật khẩu.';
  await clearAttempts();
  await createSession();
  redirect('/');
}

export async function saveSettings(_previous: string | null, form: FormData): Promise<string | null> {
  if (!(await isLoggedIn())) redirect('/');
  const id = String(form.get('id') ?? '').trim();
  if (!isInstanceId(id)) return 'ID không hợp lệ.';
  const typedUrl = String(form.get('url') ?? '').trim();
  const desktopUrl = typedUrl ? parseDesktopUrl(typedUrl) : null;
  if (typedUrl && !desktopUrl) return 'Địa chỉ desktop phải bắt đầu bằng https:// (hoặc http://localhost).';
  await saveConfig(id, desktopUrl);
  redirect('/');
}

export async function logout(): Promise<void> {
  await deleteSession();
  redirect('/');
}
