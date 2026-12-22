import { consoleUrl } from '@/lib/cloudfly';
import { respond } from '@/lib/respond';

export const GET = () => respond(async () => ({ url: await consoleUrl() }));
