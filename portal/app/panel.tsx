'use client';
import { useCallback, useEffect, useState } from 'react';
import type { Vm } from '@/lib/vm';
import { logout } from './actions';

const TIMEOUT = 3 * 60_000;

const ACTIONS = {
  start: {
    target: 'running',
    label: 'Đang bật…',
    timeout: 'Đã gửi lệnh bật nhưng VM chưa chạy. Kiểm tra trang quản trị CloudFly.',
  },
  stop: {
    target: 'stopped',
    label: 'Đang tắt…',
    timeout: 'Đã gửi lệnh tắt nhưng VM chưa tắt. Kiểm tra trang quản trị CloudFly.',
  },
} as const;

type Pending = { action: keyof typeof ACTIONS; since: number };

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
  // Kept apart so that a successful status check does not erase why an action failed.
  const [statusError, setStatusError] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);
  const [pending, setPending] = useState<Pending | null>(null);
  const [confirming, setConfirming] = useState(false);

  const refresh = useCallback(async () => {
    try {
      const next = await call<Vm>('/api/vm');
      setVm(next);
      if (pending && next.state === ACTIONS[pending.action].target) setPending(null);
      setStatusError(null);
    } catch (e) {
      setStatusError(message(e));
    }
  }, [pending]);

  useEffect(() => {
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;
    const poll = async () => {
      if (!document.hidden) await refresh();
      if (stopped) return;
      if (pending && Date.now() - pending.since > TIMEOUT) {
        setPending(null);
        setActionError(ACTIONS[pending.action].timeout);
        return;
      }
      timer = setTimeout(poll, pending ? 4_000 : 30_000);
    };
    // The first check after an action waits, because the API still reports the old state right away.
    timer = setTimeout(poll, pending ? 4_000 : 0);
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [refresh, pending]);

  async function run(action: Pending['action']) {
    setConfirming(false);
    setActionError(null);
    setPending({ action, since: Date.now() });
    try {
      await call(`/api/vm/${action}`, 'POST');
    } catch (e) {
      setPending(null);
      setActionError(message(e));
    }
  }

  const error = actionError ?? statusError;
  const running = vm?.state === 'running';
  const label = pending
    ? ACTIONS[pending.action].label
    : !vm
      ? error ? 'Không rõ trạng thái' : 'Đang kiểm tra…'
      : vm.state === 'running'
        ? 'Đang chạy'
        : vm.state === 'stopped'
          ? 'Đã tắt'
          : vm.rawStatus || 'Không rõ trạng thái';

  return (
    <section>
      <h1>{vm?.name ?? 'Skylite'}</h1>
      <p className="status" data-state={pending ? 'busy' : (vm?.state ?? 'other')} role="status">{label}</p>

      {vm?.stoppedByProvider && (
        <p className="error">CloudFly đã dừng VM này. Kiểm tra số dư tài khoản.</p>
      )}
      {error && <p className="error" role="alert">{error}</p>}

      {pending || !running ? (
        <button className="primary" onClick={() => run('start')} disabled={pending !== null || (!vm && !error)}>
          {pending ? ACTIONS[pending.action].label : 'Bật VM'}
        </button>
      ) : confirming ? (
        <div className="confirm" role="group" aria-labelledby="confirm-text">
          <p id="confirm-text">Tắt VM sẽ đóng mọi ứng dụng đang mở. Phần chưa lưu sẽ mất.</p>
          <button className="danger" onClick={() => run('stop')}>Tắt VM</button>
          <button className="secondary" onClick={() => setConfirming(false)} autoFocus>Hủy</button>
        </div>
      ) : (
        <>
          {desktopUrl && (
            <>
              <a className="primary" href={desktopUrl} target="_blank" rel="noreferrer">Mở desktop</a>
              <p className="hint">Cần bật Tailscale trên máy này. VM vừa bật thì đợi thêm khoảng một phút.</p>
            </>
          )}
          <button className="secondary" onClick={() => setConfirming(true)}>Tắt VM…</button>
        </>
      )}

      <form action={logout}>
        <button className="link">Đăng xuất</button>
      </form>
    </section>
  );
}
