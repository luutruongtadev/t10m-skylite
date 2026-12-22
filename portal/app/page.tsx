import { isLoggedIn } from '@/lib/session';
import { LoginForm } from './login-form';
import { Panel } from './panel';

export default async function Page() {
  if (!(await isLoggedIn())) return <LoginForm />;
  return <Panel desktopUrl={process.env.DESKTOP_URL?.trim() || null} />;
}
