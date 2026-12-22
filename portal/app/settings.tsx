'use client';
import { useActionState, useEffect, useState } from 'react';
import type { VmOption } from '@/lib/vm';
import { logout, saveSettings } from './actions';
import { call, message } from './client';

// The address expose.sh gives a VM's desktop.
const suggestUrl = (ip: string | null) => (ip ? `https://${ip.replaceAll('.', '-')}.sslip.io` : '');

export function Settings({ instanceId, desktopUrl }: { instanceId: string | null; desktopUrl: string | null }) {
  const [vms, setVms] = useState<VmOption[] | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [id, setId] = useState(instanceId ?? '');
  const [url, setUrl] = useState(desktopUrl ?? '');
  const [error, action, pending] = useActionState(saveSettings, null);

  useEffect(() => {
    call<VmOption[]>('/api/vms').then(setVms, (e) => setLoadError(message(e)));
  }, []);

  function pick(vm: VmOption) {
    setId(vm.id);
    // Replace an empty or suggested address, never one that was typed in.
    if (!url || vms?.some((other) => suggestUrl(other.ip) === url)) setUrl(suggestUrl(vm.ip));
  }

  return (
    <section>
      <h1>Cấu hình</h1>
      <form className="fields" action={action}>
        <fieldset>
          <legend>VM</legend>
          {loadError ? (
            <p className="error" role="alert">{loadError}</p>
          ) : !vms ? (
            <p className="hint" role="status">Đang tải danh sách…</p>
          ) : vms.length === 0 ? (
            <p className="hint">Không thấy VM nào trong tài khoản CloudFly này.</p>
          ) : (
            vms.map((vm) => (
              <label key={vm.id} className="vm">
                <input type="radio" name="vm" checked={vm.id === id} onChange={() => pick(vm)} />
                <span>
                  <strong>{vm.name}</strong>
                  <span className="hint">{vm.ip ?? 'Chưa có IP'}</span>
                </span>
              </label>
            ))
          )}
        </fieldset>

        <label htmlFor="id">ID của VM</label>
        <input id="id" name="id" value={id} onChange={(e) => setId(e.target.value)} autoComplete="off" spellCheck={false} required />

        <label htmlFor="url">Địa chỉ desktop</label>
        <input id="url" name="url" type="url" value={url} onChange={(e) => setUrl(e.target.value)} autoComplete="off" placeholder="https://…" />

        {error && <p className="error" role="alert">{error}</p>}
        <button className="primary" disabled={pending}>{pending ? 'Đang lưu…' : 'Lưu'}</button>
      </form>

      <form className="links" action={logout}>
        {instanceId && <a className="link" href="/">Quay lại</a>}
        <button className="link">Đăng xuất</button>
      </form>
    </section>
  );
}
