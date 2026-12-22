import { startVm } from '@/lib/cloudfly';
import { respond } from '@/lib/respond';

export const POST = () =>
  respond(async () => {
    await startVm();
    return { ok: true };
  });
