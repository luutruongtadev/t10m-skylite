export type Vm = {
  name: string;
  /** CloudFly's status, e.g. ACTIVE or STOPPED. */
  status: string;
  state: 'running' | 'stopped' | 'error' | 'other';
  /** A task such as powering-on is under way. */
  busy: boolean;
  label: string;
  /** What CloudFly allows right now, e.g. start, shutoff, reboot, console. */
  actions: string[];
  ip: string | null;
  region: string | null;
  os: string | null;
  vcpus: number | null;
  ramGb: number | null;
  diskGb: number | null;
  /** Billed by the hour (postpaid), as opposed to a prepaid plan. */
  hourly: boolean;
};

export type Usage = {
  cpu: Reading | null;
  memory: Reading | null;
  pricePerHour: number | null;
};

export type Reading = { value: number; unit: string };

export type VmOption = { id: string; name: string; ip: string | null };

export const POWER_ACTIONS = ['start', 'stop', 'reboot', 'reboot-hard'] as const;
export type PowerAction = (typeof POWER_ACTIONS)[number];
