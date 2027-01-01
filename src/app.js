import { createServer } from 'node:http';
import { openDatabase } from './db.js';
import { Router, HttpError, sendJson } from './http.js';
import { normalizeEmail } from './validate.js';
import { registerAccountRoutes } from './routes/accounts.js';
import { registerProductRoutes } from './routes/products.js';
import { registerCartRoutes } from './routes/cart.js';
import { registerOrderRoutes } from './routes/orders.js';

export function parseAdminEmails(value = '') {
  return new Set(value.split(',').map(normalizeEmail).filter(Boolean));
}

/**
 * Builds the HTTP server.
 * - dbPath: SQLite file, or ':memory:' (default).
 * - adminEmails: emails whose accounts are admins. Used to bootstrap the first
 *   admin; existing accounts with these emails are promoted at startup, and new
 *   sign-ups with them start as admin.
 */
export function createApp({ dbPath = ':memory:', adminEmails = new Set() } = {}) {
  const db = openDatabase(dbPath);
  const promote = db.prepare('UPDATE users SET is_admin = 1 WHERE email = ?');
  for (const email of adminEmails) promote.run(email);

  const router = new Router();
  router.get('/health', async (req, res) => sendJson(res, 200, { status: 'ok' }));
  const ctx = { db, adminEmails };
  registerAccountRoutes(router, ctx);
  registerProductRoutes(router, ctx);
  registerCartRoutes(router, ctx);
  registerOrderRoutes(router, ctx);

  const server = createServer(async (req, res) => {
    try {
      const path = new URL(req.url, 'http://localhost').pathname;
      const match = router.match(req.method, path);
      if (!match) throw new HttpError(404, 'not_found', 'Not found.');
      if (match.allowed) {
        res.setHeader('allow', match.allowed.join(', '));
        throw new HttpError(405, 'method_not_allowed', 'Method not allowed.');
      }
      await match.handler(req, res, match.params);
    } catch (err) {
      if (err instanceof HttpError) {
        sendJson(res, err.status, { error: { code: err.code, message: err.message, ...err.details } });
      } else {
        console.error(err);
        if (!res.headersSent) {
          sendJson(res, 500, { error: { code: 'internal_error', message: 'Something went wrong.' } });
        } else {
          res.end();
        }
      }
    }
  });
  server.on('close', () => db.close());
  return { server, db };
}
