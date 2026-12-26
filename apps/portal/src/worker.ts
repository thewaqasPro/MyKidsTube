import { handle } from '@astrojs/cloudflare/handler';
import { runMaintenance } from './lib/maintenance';

export default {
  fetch: handle,
  async scheduled(_event: unknown, env: any) {
    await runMaintenance(env.DB);
  },
};
