import { stopVm } from '@/lib/cloudfly';
import { respond } from '@/lib/respond';

export const POST = () =>
  respond(async () => {
    await stopVm();
    return { ok: true };
  });
