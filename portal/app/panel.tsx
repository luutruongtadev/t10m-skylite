'use client';
import { useCallback, useEffect, useState } from 'react';
import type { Vm } from '@/lib/vm';
import { logout } from './actions';

const START_TIMEOUT = 3 * 60_000;

async function call<T>(url: string, method = 'GET'): Promise<T> {
  const res = await fetch(url, { method, cache: 'no-store' });
  if (res.status === 401) window.location.reload();
  const body = await res.json().catch(() => null);
  if (!res.ok) throw new Error(body?.error ?? 'Portal gặp lỗi. Thử lại sau.');
  return body as T;
}

const message = (error: unknown) =>
  error instanceof TypeError ? 'Mất kết nối mạng.' : (error as Error).message;

export function Panel({ desktopUrl }: { desktopUrl: string | null }) {
  const [vm, setVm] = useState<Vm | null>(null);
  // Kept apart so that a successful status check does not erase why a start failed.
  const [statusError, setStatusError] = useState<string | null>(null);
  const [startError, setStartError] = useState<string | null>(null);
  const [startedAt, setStartedAt] = useState<number | null>(null);
  const starting = startedAt !== null;

  const refresh = useCallback(async () => {
    try {
      const next = await call<Vm>('/api/vm');
      setVm(next);
      if (next.state === 'running') {
        setStartedAt(null);
        setStartError(null);
      }
      setStatusError(null);
    } catch (e) {
      setStatusError(message(e));
    }
  }, []);

  useEffect(() => {
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;
    const poll = async () => {
      if (!document.hidden) await refresh();
      if (startedAt !== null && Date.now() - startedAt > START_TIMEOUT) {
        setStartedAt(null);
        setStartError('Đã gửi lệnh bật nhưng VM chưa chạy. Kiểm tra trang quản trị CloudFly.');
        return;
      }
      if (!stopped) timer = setTimeout(poll, starting ? 4_000 : 30_000);
    };
    // The first check after a start waits, because the API still says "stopped" right away.
    timer = setTimeout(poll, starting ? 4_000 : 0);
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [refresh, starting, startedAt]);

  async function start() {
    setStartError(null);
    setStartedAt(Date.now());
    try {
      await call('/api/vm/start', 'POST');
    } catch (e) {
      setStartedAt(null);
      setStartError(message(e));
    }
  }

  const error = startError ?? statusError;
  const running = vm?.state === 'running';
  const label = starting
    ? 'Đang bật…'
    : !vm
      ? error ? 'Không rõ trạng thái' : 'Đang kiểm tra…'
      : vm.state === 'running'
        ? 'Đang chạy'
        : vm.state === 'stopped'
          ? 'Đang tắt'
          : vm.rawStatus || 'Không rõ trạng thái';

  return (
    <section>
      <h1>{vm?.name ?? 'Skylite'}</h1>
      <p className="status" data-state={starting ? 'busy' : (vm?.state ?? 'other')} role="status">{label}</p>

      {vm?.stoppedByProvider && (
        <p className="error">CloudFly đã dừng VM này. Kiểm tra số dư tài khoản.</p>
      )}
      {error && <p className="error" role="alert">{error}</p>}

      {running && desktopUrl ? (
        <>
          <a className="primary" href={desktopUrl} target="_blank" rel="noreferrer">Mở desktop</a>
          <p className="hint">Cần bật Tailscale trên máy này. VM vừa bật thì đợi thêm khoảng một phút.</p>
        </>
      ) : (
        !running && (
          <button className="primary" onClick={start} disabled={starting || (!vm && !error)}>
            {starting ? 'Đang bật…' : 'Bật VM'}
          </button>
        )
      )}

      <form action={logout}>
        <button className="link">Đăng xuất</button>
      </form>
    </section>
  );
}
