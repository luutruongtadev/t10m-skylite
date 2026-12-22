import { power } from '@/lib/cloudfly';
import { respond } from '@/lib/respond';
import { POWER_ACTIONS, type PowerAction } from '@/lib/vm';

export async function POST(_request: Request, { params }: RouteContext<'/api/vm/[action]'>) {
  const { action } = await params;
  if (!POWER_ACTIONS.includes(action as PowerAction)) return Response.json({ error: 'Không có thao tác này.' }, { status: 404 });
  return respond(() => power(action as PowerAction));
}
