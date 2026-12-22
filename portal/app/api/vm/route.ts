import { getVm } from '@/lib/cloudfly';
import { respond } from '@/lib/respond';

export const GET = () => respond(getVm);
