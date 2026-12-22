import 'server-only';
import { CloudflyError } from './cloudfly';
import { isLoggedIn } from './session';

export async function respond(action: () => Promise<unknown>): Promise<Response> {
  if (!(await isLoggedIn())) {
    return Response.json({ error: 'Phiên đăng nhập đã hết hạn.' }, { status: 401 });
  }
  try {
    return Response.json((await action()) ?? { ok: true });
  } catch (error) {
    if (error instanceof CloudflyError) {
      return Response.json({ error: error.message }, { status: 502 });
    }
    throw error;
  }
}
