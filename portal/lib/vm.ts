export type Vm = {
  name: string;
  state: 'running' | 'stopped' | 'other';
  rawStatus: string;
  stoppedByProvider: boolean;
};
