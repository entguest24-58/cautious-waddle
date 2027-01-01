import { createApp, parseAdminEmails } from './app.js';

const port = Number(process.env.PORT ?? 3000);
const dbPath = process.env.DATABASE_PATH ?? 'store.db';
const adminEmails = parseAdminEmails(process.env.ADMIN_EMAILS);

const { server } = createApp({ dbPath, adminEmails });
server.listen(port, () => {
  console.log(`Store API listening on http://localhost:${port} (database: ${dbPath})`);
  if (adminEmails.size === 0) {
    console.log('No ADMIN_EMAILS set: nobody can manage products until an admin exists.');
  }
});

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => server.close(() => process.exit(0)));
}
