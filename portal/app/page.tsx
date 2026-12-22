import { getConfig } from '@/lib/config';
import { isLoggedIn } from '@/lib/session';
import { LoginForm } from './login-form';
import { Panel } from './panel';
import { Settings } from './settings';

export default async function Page({ searchParams }: PageProps<'/'>) {
  if (!(await isLoggedIn())) return <LoginForm />;
  const config = await getConfig();
  if (!config.instanceId || 'cau-hinh' in (await searchParams)) return <Settings {...config} />;
  return <Panel key={config.instanceId} desktopUrl={config.desktopUrl} />;
}
