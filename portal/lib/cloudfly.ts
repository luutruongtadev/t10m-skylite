import 'server-only';
import type { Vm } from './vm';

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
    throw new CloudflyError('Không tìm thấy VM. Kiểm tra CLOUDFLY_INSTANCE_ID.');
  }
  throw new CloudflyError(`CloudFly báo lỗi ${res.status}.`);
}

const instanceId = () => encodeURIComponent(env('CLOUDFLY_INSTANCE_ID'));

export async function getVm(): Promise<Vm> {
  let res = await request(`/v2/instances/${instanceId()}`, 'GET');
  // Reading an instance is only known to exist on the unversioned path.
  if (res.status === 404 || res.status === 405) {
    res = await request(`/instances/${instanceId()}`, 'GET');
  }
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
  await check(await request(`/v2/instances/${instanceId()}/start`, 'POST'));
}

export async function stopVm(): Promise<void> {
  let res = await request(`/v2/instances/${instanceId()}/stop`, 'POST');
  // Assumed to mirror /start. The unversioned API is known to stop with a GET.
  if (res.status === 404 || res.status === 405) {
    res = await request(`/instances/${instanceId()}/stop`, 'GET');
  }
  await check(res);
}
