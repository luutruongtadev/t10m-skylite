import 'server-only';
// CloudFly API v2, as documented at https://docs.cloudfly.vn/api
import { getConfig } from './config';
import type { PowerAction, Reading, Usage, Vm, VmOption } from './vm';

const BASE_URL = process.env.CLOUDFLY_BASE_URL ?? 'https://api.cloudfly.vn/backend/vi/api';

/** An error whose message is safe and useful to show in the portal. */
export class CloudflyError extends Error {}

// eslint-disable-next-line @typescript-eslint/no-explicit-any -- CloudFly's JSON is checked field by field.
type Json = Record<string, any>;

async function request(path: string, method: 'GET' | 'POST' = 'GET', body?: object): Promise<Response> {
  const token = process.env.CLOUDFLY_API_TOKEN?.trim();
  if (!token) throw new CloudflyError('Chưa đặt biến CLOUDFLY_API_TOKEN trên Vercel.');
  try {
    return await fetch(`${BASE_URL}/v2${path}`, {
      method,
      headers: {
        Authorization: `Token ${token}`,
        Accept: 'application/json',
        ...(body && { 'Content-Type': 'application/json' }),
      },
      body: body && JSON.stringify(body),
      cache: 'no-store',
      signal: AbortSignal.timeout(15_000),
    });
  } catch (error) {
    console.error('CloudFly request failed', method, path, error);
    throw new CloudflyError('Không kết nối được tới CloudFly.');
  }
}

async function json(res: Response): Promise<Json> {
  const data = await res.json().catch(() => null);
  if (res.ok) return data ?? {};
  console.error('CloudFly answered', res.status, JSON.stringify(data)?.slice(0, 500));
  if (res.status === 401) {
    throw new CloudflyError('CloudFly từ chối khoá API. Kiểm tra CLOUDFLY_API_TOKEN, và tắt giới hạn IP của khoá vì IP của Vercel thay đổi.');
  }
  if (res.status === 403) throw new CloudflyError('Tài khoản CloudFly không có quyền làm việc này.');
  if (res.status === 404) throw new CloudflyError('Không tìm thấy VM. Vào Cấu hình để chọn lại.');
  // Refusals because of the VM's state come with a translated message meant for people.
  const detail = data?.detail;
  if ((res.status === 400 || res.status === 409) && typeof detail === 'string' && detail.length <= 200) {
    throw new CloudflyError(`CloudFly: ${detail}`);
  }
  throw new CloudflyError(`CloudFly báo lỗi ${res.status}.`);
}

async function instancePath(): Promise<string> {
  const { instanceId } = await getConfig();
  if (!instanceId) throw new CloudflyError('Chưa chọn VM.');
  return `/instances/${instanceId}`;
}

const STATUS_LABELS: Record<string, string> = {
  ACTIVE: 'Đang chạy',
  STOPPED: 'Đã tắt',
  BUILDING: 'Đang khởi tạo',
  SUSPENDED: 'Bị tạm ngưng, thường do quá hạn thanh toán',
  ERROR: 'Lỗi',
  PAUSED: 'Tạm dừng',
  RESCUED: 'Chế độ Rescue',
  RESIZED: 'Đã đổi cấu hình, chờ xác nhận',
  BOOTED_FROM_ISO: 'Khởi động từ ISO',
};

function taskLabel(task: string): string {
  if (task === 'powering-on') return 'Đang bật…';
  if (task === 'powering-off') return 'Đang tắt…';
  if (task.startsWith('reboot')) return 'Đang khởi động lại…';
  return 'Đang bận…';
}

const number = (value: unknown) => (typeof value === 'number' && Number.isFinite(value) ? value : null);
const text = (value: unknown) => (typeof value === 'string' && value ? value : null);

function toVm(data: Json): Vm {
  const status = String(data.status ?? '').toUpperCase();
  const task = text(data.task_state);
  const flavor = data.flavor ?? {};
  const memoryMb = number(flavor.memory_mb);
  return {
    name: text(data.name) ?? 'VM',
    status,
    state: status === 'ACTIVE' ? 'running' : status === 'STOPPED' ? 'stopped' : status === 'ERROR' ? 'error' : 'other',
    busy: task !== null || status === 'BUILDING' || status === 'REBUILD',
    label: task ? taskLabel(task) : (STATUS_LABELS[status] ?? text(data.display_status) ?? status),
    actions: Array.isArray(data.allowed_actions) ? data.allowed_actions.filter((a: unknown) => typeof a === 'string') : [],
    ip: text(data.accessIPv4),
    region: text(data.region),
    os: text(data.image?.name),
    vcpus: number(flavor.vcpus),
    ramGb: number(flavor.memory_gb) ?? (memoryMb === null ? null : memoryMb / 1024),
    diskGb: number(flavor.root_gb),
    hourly: data.service?.product?.billing_type === 'postpaid',
  };
}

export async function listVms(): Promise<VmOption[]> {
  const data = await json(await request('/instances?page_size=100&ordering=name'));
  const items: Json[] = Array.isArray(data.results) ? data.results : [];
  return items
    .filter((vm) => typeof vm?.id === 'string')
    .map((vm) => ({ id: vm.id, name: text(vm.name) ?? vm.id, ip: text(vm.accessIPv4) }));
}

async function fetchVm(): Promise<Json> {
  return json(await request(await instancePath()));
}

export async function getVm(): Promise<Vm> {
  return toVm(await fetchVm());
}

export async function power(action: PowerAction): Promise<void> {
  const path = await instancePath();
  if (action === 'start' || action === 'stop') await json(await request(`${path}/${action}`, 'POST'));
  else await json(await request(`${path}/reboot`, 'POST', { reboot_type: action === 'reboot-hard' ? 'hard' : 'soft' }));
}

/** A short-lived link to the VM's screen, for when the desktop itself does not answer. */
export async function consoleUrl(): Promise<string> {
  const data = await json(await request(`${await instancePath()}/get_console_url`));
  const url = text((data.remote_console ?? data.console)?.url);
  if (!url || !url.startsWith('https://')) throw new CloudflyError('CloudFly không trả về địa chỉ console.');
  return url;
}

async function latest(path: string, type: 'vcpu' | 'memory'): Promise<Reading | null> {
  try {
    const series = await json(await request(`${path}/metrics?metric_type=${type}&start_time=1h`));
    if (!Array.isArray(series)) return null;
    for (const item of series) {
      const values = (Array.isArray(item?.values) ? item.values : [])
        .map((pair: unknown) => Number(Array.isArray(pair) ? pair[1] : NaN))
        .filter(Number.isFinite);
      if (values.length) return { value: values.at(-1), unit: text(item.measurement) ?? '' };
    }
  } catch (error) {
    console.error('CloudFly metrics', type, error);
  }
  return null;
}

// Prices change rarely, so one answer per configuration is reused for a while.
const prices = new Map<string, { value: number | null; until: number }>();

async function pricePerHour(data: Json): Promise<number | null> {
  const vm = toVm(data);
  const group = number(data.flavor?.flavor_group?.id);
  if (!vm.hourly || !vm.region || !vm.os || group === null || !vm.vcpus || !vm.ramGb || !vm.diskGb) return null;
  const body = { region: vm.region, image_name: vm.os, flavor_group: group, vcpus: vm.vcpus, ram: Math.round(vm.ramGb), disk: vm.diskGb };
  const key = JSON.stringify(body);
  const cached = prices.get(key);
  if (cached && cached.until > Date.now()) return cached.value;
  let value: number | null = null;
  try {
    value = number((await json(await request('/instances/get_price', 'POST', body))).price_per_hour);
  } catch (error) {
    console.error('CloudFly price', error);
  }
  prices.set(key, { value, until: Date.now() + 60 * 60_000 });
  return value;
}

export async function getUsage(): Promise<Usage> {
  const path = await instancePath();
  const data = await fetchVm();
  const running = String(data.status).toUpperCase() === 'ACTIVE';
  const [cpu, memory, price] = await Promise.all([
    running ? latest(path, 'vcpu') : null,
    running ? latest(path, 'memory') : null,
    pricePerHour(data),
  ]);
  return { cpu, memory, pricePerHour: price };
}
