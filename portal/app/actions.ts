'use server';
import { redirect } from 'next/navigation';
import { checkPassword, createSession, deleteSession } from '@/lib/session';

export async function login(_previous: string | null, form: FormData): Promise<string | null> {
  if (!checkPassword(String(form.get('password') ?? ''))) return 'Sai mật khẩu.';
  await createSession();
  redirect('/');
}

export async function logout(): Promise<void> {
  await deleteSession();
  redirect('/');
}
