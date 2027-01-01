import {
  createSession, deleteSession, bearerToken, hashPassword, verifyPassword,
  requireUser, requireAdmin,
} from '../auth.js';
import { readJson, sendJson, badRequest, unauthorized, forbidden, notFound, conflict, idParam } from '../http.js';
import { parseEmail, parsePassword } from '../validate.js';
import { isUniqueViolation, transaction } from '../db.js';

const emailTaken = () =>
  conflict('email_taken', 'This email is already registered.');

export const userView = (row) => ({
  id: row.id,
  email: row.email,
  is_admin: row.is_admin === 1 || row.isAdmin === true,
  role: row.is_admin === 1 || row.isAdmin === true ? 'admin' : 'customer',
});

const getUser = (db, id) => db.prepare('SELECT id, email, is_admin FROM users WHERE id = ?').get(id);

export function registerAccountRoutes(router, { db, adminEmails }) {
  router.post('/api/auth/signup', async (req, res) => {
    const body = await readJson(req);
    const email = parseEmail(body.email);
    const password = parsePassword(body.password);
    const isAdmin = adminEmails.has(email) ? 1 : 0;
    let user;
    try {
      // The UNIQUE constraint on the normalized email is the guarantee: two
      // simultaneous sign-ups cannot both insert, whatever the timing.
      const { lastInsertRowid } = db
        .prepare('INSERT INTO users (email, password_hash, is_admin) VALUES (?, ?, ?)')
        .run(email, hashPassword(password), isAdmin);
      user = getUser(db, Number(lastInsertRowid));
    } catch (err) {
      if (isUniqueViolation(err)) throw emailTaken();
      throw err;
    }
    sendJson(res, 201, { user: userView(user), token: createSession(db, user.id) });
  });

  router.post('/api/auth/login', async (req, res) => {
    const body = await readJson(req);
    const email = typeof body.email === 'string' ? body.email.trim().toLowerCase() : '';
    const row = db.prepare('SELECT id, email, is_admin, password_hash FROM users WHERE email = ?').get(email);
    if (!row || typeof body.password !== 'string' || !verifyPassword(body.password, row.password_hash)) {
      throw unauthorized('Email or password is incorrect.');
    }
    sendJson(res, 200, { user: userView(row), token: createSession(db, row.id) });
  });

  router.post('/api/auth/logout', async (req, res) => {
    requireUser(db, req);
    deleteSession(db, bearerToken(req));
    sendJson(res, 204);
  });

  router.get('/api/me', async (req, res) => {
    const me = requireUser(db, req);
    sendJson(res, 200, { user: userView(getUser(db, me.id)) });
  });

  // Profile edits. Only email and password can be changed here; any other
  // field in the body (such as is_admin) is ignored. A user can edit only
  // their own profile.
  const updateProfile = async (req, res, targetId) => {
    const me = requireUser(db, req);
    if (targetId !== me.id) throw forbidden('You can only edit your own profile.');
    const body = await readJson(req);
    const email = body.email === undefined ? undefined : parseEmail(body.email);
    const password = body.password === undefined ? undefined : parsePassword(body.password);
    if (email === undefined && password === undefined) {
      throw badRequest('nothing_to_update', 'Send an email or password to change.');
    }
    try {
      transaction(db, () => {
        if (email !== undefined) db.prepare('UPDATE users SET email = ? WHERE id = ?').run(email, me.id);
        if (password !== undefined) {
          db.prepare('UPDATE users SET password_hash = ? WHERE id = ?').run(hashPassword(password), me.id);
        }
      });
    } catch (err) {
      if (isUniqueViolation(err)) throw emailTaken();
      throw err;
    }
    sendJson(res, 200, { user: userView(getUser(db, me.id)) });
  };

  router.patch('/api/me', (req, res) => updateProfile(req, res, requireUser(db, req).id));
  router.patch('/api/users/:id', (req, res, { id }) => updateProfile(req, res, idParam(id, 'User')));

  router.get('/api/users', async (req, res) => {
    requireAdmin(db, req);
    const rows = db.prepare('SELECT id, email, is_admin FROM users ORDER BY id').all();
    sendJson(res, 200, { users: rows.map(userView) });
  });

  // Admins mark other accounts as admin (or remove the marking). The store can
  // have several admins; it must always keep at least one.
  router.put('/api/users/:id/admin', async (req, res, params) => {
    requireAdmin(db, req);
    const targetId = idParam(params.id, 'User');
    const body = await readJson(req);
    if (typeof body.is_admin !== 'boolean') {
      throw badRequest('invalid_is_admin', 'is_admin must be true or false.');
    }
    const user = transaction(db, () => {
      if (!getUser(db, targetId)) throw notFound('User not found.');
      if (!body.is_admin) {
        const { n } = db.prepare('SELECT count(*) AS n FROM users WHERE is_admin = 1 AND id != ?').get(targetId);
        if (n === 0) throw conflict('last_admin', 'The store must keep at least one admin.');
      }
      db.prepare('UPDATE users SET is_admin = ? WHERE id = ?').run(body.is_admin ? 1 : 0, targetId);
      return getUser(db, targetId);
    });
    sendJson(res, 200, { user: userView(user) });
  });
}
