'use client';
import { useCallback, useEffect, useState } from 'react';
import type { PowerAction, Usage, Vm } from '@/lib/vm';
import { call, message } from './client';
import { logout } from './actions';

const TIMEOUT = 5 * 60_000;

// A reboot ends in the state it started from, and CloudFly may not show it busy right
// after the command. So it only counts as done once it was seen busy, or after SETTLE.
const ACTIONS: Record<PowerAction, { label: string; target: Vm['state']; sameState?: true }> = {
  start: { label: 'Đang bật…', target: 'running' },
  stop: { label: 'Đang tắt…', target: 'stopped' },
  reboot: { label: 'Đang khởi động lại…', target: 'running', sameState: true },
  'reboot-hard': { label: 'Đang khởi động lại…', target: 'running', sameState: true },
};
const SETTLE = 20_000;

type Pending = { action: PowerAction; since: number; seenBusy: boolean };
type Confirm = 'stop' | 'reboot' | null;

const vnd = new Intl.NumberFormat('vi-VN', { maximumFractionDigits: 0 });
const decimal = new Intl.NumberFormat('vi-VN', { maximumFractionDigits: 1 });

function reading(r: Usage['cpu']) {
  if (!r) return null;
  return r.unit === 'percent' ? `${decimal.format(r.value)}%` : `${decimal.format(r.value)} ${r.unit}`.trim();
}

export function Panel({ desktopUrl }: { desktopUrl: string | null }) {
  const [vm, setVm] = useState<Vm | null>(null);
  const [usage, setUsage] = useState<Usage | null>(null);
  // Kept apart so that a successful status check does not erase why an action failed.
  const [statusError, setStatusError] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);
  const [pending, setPending] = useState<Pending | null>(null);
  const [confirm, setConfirm] = useState<Confirm>(null);

  const refresh = useCallback(async () => {
    try {
      const next = await call<Vm>('/api/vm');
      setVm(next);
      setStatusError(null);
      setPending((p) => {
        if (!p) return p;
        const seenBusy = p.seenBusy || next.busy;
        const { target, sameState } = ACTIONS[p.action];
        const done = !next.busy && next.state === target && (!sameState || seenBusy || Date.now() - p.since > SETTLE);
        return done ? null : { ...p, seenBusy };
      });
    } catch (e) {
      setStatusError(message(e));
    }
  }, []);

  const busy = pending !== null || vm?.busy === true;

  useEffect(() => {
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;
    const poll = async () => {
      if (!document.hidden) await refresh();
      if (stopped) return;
      timer = setTimeout(poll, busy ? 5_000 : 30_000);
    };
    // The first check after an action waits, because the API still reports the old state right away.
    timer = setTimeout(poll, pending ? 5_000 : 0);
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [refresh, busy, pending]);

  useEffect(() => {
    if (!pending) return;
    const timer = setTimeout(() => {
      setPending(null);
      setActionError('Đã gửi lệnh nhưng VM chưa xong sau 5 phút. Kiểm tra trang quản trị CloudFly.');
    }, TIMEOUT - (Date.now() - pending.since));
    return () => clearTimeout(timer);
  }, [pending]);

  // Load and price only change slowly.
  const running = vm?.state === 'running';
  const loaded = vm !== null;
  useEffect(() => {
    if (!loaded) return;
    let stopped = false;
    const load = () => {
      if (!document.hidden) call<Usage>('/api/vm/usage').then((u) => !stopped && setUsage(u), () => {});
    };
    load();
    const timer = setInterval(load, 60_000);
    return () => {
      stopped = true;
      clearInterval(timer);
    };
  }, [loaded, running]);

  async function run(action: PowerAction) {
    setConfirm(null);
    setActionError(null);
    setPending({ action, since: Date.now(), seenBusy: false });
    try {
      await call(`/api/vm/${action}`, 'POST');
    } catch (e) {
      setPending(null);
      setActionError(message(e));
    }
  }

  async function openConsole() {
    setActionError(null);
    // Opened before the request, so that the browser does not treat it as a pop-up.
    const tab = window.open('', '_blank');
    try {
      const { url } = await call<{ url: string }>('/api/vm/console');
      if (tab) {
        tab.opener = null;
        tab.location.href = url;
      } else window.location.href = url;
    } catch (e) {
      tab?.close();
      setActionError(message(e));
    }
  }

  const error = actionError ?? statusError;
  const can = (action: string) => !busy && vm?.actions.includes(action);
  const label = pending ? ACTIONS[pending.action].label : vm ? vm.label : error ? 'Không rõ trạng thái' : 'Đang kiểm tra…';
  const spec = vm && [
    vm.vcpus && `${vm.vcpus}\u00a0vCPU`,
    vm.ramGb && `${decimal.format(vm.ramGb)}\u00a0GB\u00a0RAM`,
    vm.diskGb && `${vm.diskGb}\u00a0GB`,
  ].filter(Boolean).join(' · ');
  const cpu = running ? reading(usage?.cpu ?? null) : null;
  const memory = running ? reading(usage?.memory ?? null) : null;
  const price = usage?.pricePerHour ?? null;

  return (
    <section>
      <h1>{vm?.name ?? 'Skylite'}</h1>
      <p className="status" data-state={busy ? 'busy' : (vm?.state ?? 'other')} role="status">{label}</p>

      {vm && (
        <dl className="facts">
          {vm.ip && <><dt>IP</dt><dd>{vm.ip}</dd></>}
          {spec && <><dt>Cấu hình</dt><dd>{spec}</dd></>}
          {vm.os && <><dt>Hệ điều hành</dt><dd>{vm.os}</dd></>}
          {(cpu || memory) && <><dt>Đang dùng</dt><dd>{[cpu && `CPU ${cpu}`, memory && `RAM ${memory}`].filter(Boolean).join(' · ')}</dd></>}
          {price !== null && <><dt>Chi phí</dt><dd>{vnd.format(price)} đ/giờ, khoảng {vnd.format(price * 24 * 30)} đ/tháng</dd></>}
        </dl>
      )}
      {vm?.hourly && <p className="hint">Máy theo giờ vẫn bị tính phí ổ đĩa và IP khi đã tắt.</p>}

      {error && <p className="error" role="alert">{error}</p>}

      {confirm ? (
        <div className="confirm" role="group" aria-labelledby="confirm-text">
          <p id="confirm-text">
            {confirm === 'stop' ? 'Tắt VM' : 'Khởi động lại'} sẽ đóng mọi ứng dụng đang mở. Phần chưa lưu sẽ mất.
          </p>
          {confirm === 'stop' ? (
            <button className="danger" onClick={() => run('stop')}>Tắt VM</button>
          ) : (
            <>
              <button className="danger" onClick={() => run('reboot')}>Khởi động lại</button>
              <button className="secondary" onClick={() => run('reboot-hard')}>Ngắt nguồn rồi bật lại</button>
            </>
          )}
          <button className="secondary" onClick={() => setConfirm(null)} autoFocus>Hủy</button>
        </div>
      ) : running && !busy ? (
        <div className="actions">
          {desktopUrl && (
            <a className="primary" href={desktopUrl} target="_blank" rel="noreferrer">Mở desktop</a>
          )}
          {can('console') && (
            <button className="secondary" onClick={openConsole}>Màn hình console</button>
          )}
          <div className="row">
            {can('reboot') && <button className="secondary" onClick={() => setConfirm('reboot')}>Khởi động lại…</button>}
            {can('shutoff') && <button className="secondary" onClick={() => setConfirm('stop')}>Tắt VM…</button>}
          </div>
          {desktopUrl && <p className="hint">Vừa bật thì đợi thêm khoảng một phút. Chỉ mở được từ IP đã cho phép trên VM.</p>}
        </div>
      ) : vm?.state === 'error' && !busy ? (
        <button className="primary" onClick={() => run('reboot-hard')}>Ngắt nguồn rồi bật lại</button>
      ) : (
        <button className="primary" onClick={() => run('start')} disabled={!can('start')}>
          {busy ? label : 'Bật VM'}
        </button>
      )}

      <form className="links" action={logout}>
        <a className="link" href="/?cau-hinh">Cấu hình</a>
        <button className="link">Đăng xuất</button>
      </form>
    </section>
  );
}
