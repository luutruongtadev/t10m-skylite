export type Vm = {
  name: string;
  state: 'running' | 'stopped' | 'other';
  rawStatus: string;
  stoppedByProvider: boolean;
};

export type VmOption = { id: string; name: string; ip: string | null };
