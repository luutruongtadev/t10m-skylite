import 'server-only';
import { getConfig } from './config';
import type { Vm, VmOption } from './vm';

const BASE_URL = process.env.CLOUDFLY_BASE_URL ?? 'https://api.cloudfly.vn/backend/api';

/** An error whose message is safe and useful to show in the portal. */
export class CloudflyError extends Error {}

function env(name: string): string {
  const value = process.env[name]?.trim();
  if (!value) throw new CloudflyError(`Thiếu biến môi trường ${name}.`);
  return value;
}

async function request(path: string, method: 'GET' | 'POST'): Promise<Response> {
  const token = env('CLOUDFLY_API_TOKEN');
  try {
    return await fetch(`${BASE_URL}${path}`, {
      method,
      headers: { Authorization: `Token ${token}`, Accept: 'application/json' },
      cache: 'no-store',
      signal: AbortSignal.timeout(15_000),
    });
  } catch (error) {
    console.error('CloudFly request failed', method, error);
    throw new CloudflyError('Không kết nối được tới CloudFly.');
  }
}

async function check(res: Response): Promise<void> {
  if (res.ok) return;
  console.error('CloudFly answered', res.status, (await res.text()).slice(0, 500));
  if (res.status === 401 || res.status === 403) {
    throw new CloudflyError('CloudFly từ chối token. Kiểm tra CLOUDFLY_API_TOKEN.');
  }
  if (res.status === 404) {
    throw new CloudflyError('Không tìm thấy VM. Vào Cấu hình để chọn lại.');
  }
  throw new CloudflyError(`CloudFly báo lỗi ${res.status}.`);
}

async function instancePath(): Promise<string> {
  const { instanceId } = await getConfig();
  if (!instanceId) throw new CloudflyError('Chưa chọn VM.');
  return `/instances/${instanceId}`;
}

// Starting is documented under /v2. Everything else is only known to exist on the
// unversioned API, so that is used when /v2 does not have it.
async function readWithFallback(path: string): Promise<Response> {
  const res = await request(`/v2${path}`, 'GET');
  return res.status === 404 || res.status === 405 ? request(path, 'GET') : res;
}

export async function listVms(): Promise<VmOption[]> {
  const res = await readWithFallback('/instances');
  await check(res);
  const data = await res.json().catch(() => null);
  const items: unknown[] = Array.isArray(data) ? data : Array.isArray(data?.results) ? data.results : [];
  return items.flatMap((item) => {
    const vm = item as { id?: unknown; display_name?: string; name?: string; accessIPv4?: string } | null;
    if (typeof vm?.id !== 'string') return [];
    return [{ id: vm.id, name: vm.display_name || vm.name || vm.id, ip: vm.accessIPv4 || null }];
  });
}

export async function getVm(): Promise<Vm> {
  const res = await readWithFallback(await instancePath());
  await check(res);

  const data = await res.json().catch(() => null);
  const status = typeof data?.status === 'string' ? data.status.toUpperCase() : '';
  return {
    name: data?.display_name || data?.name || 'VM',
    state: status === 'ACTIVE' ? 'running' : status === 'SHUTOFF' || status === 'STOPPED' ? 'stopped' : 'other',
    rawStatus: status,
    stoppedByProvider: data?.stopped_by_cloudfly === true,
  };
}

export async function startVm(): Promise<void> {
  await check(await request(`/v2${await instancePath()}/start`, 'POST'));
}

export async function stopVm(): Promise<void> {
  const path = await instancePath();
  let res = await request(`/v2${path}/stop`, 'POST');
  // Assumed to mirror /start. The unversioned API is known to stop with a GET.
  if (res.status === 404 || res.status === 405) {
    res = await request(`${path}/stop`, 'GET');
  }
  await check(res);
}
