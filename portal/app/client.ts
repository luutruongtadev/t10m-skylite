export async function call<T>(url: string, method = 'GET'): Promise<T> {
  const res = await fetch(url, { method, cache: 'no-store' });
  if (res.status === 401) window.location.reload();
  const body = await res.json().catch(() => null);
  if (!res.ok) throw new Error(body?.error ?? 'Portal gặp lỗi. Thử lại sau.');
  return body as T;
}

export const message = (error: unknown) =>
  error instanceof TypeError ? 'Mất kết nối mạng.' : (error as Error).message;
