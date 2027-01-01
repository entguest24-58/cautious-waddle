import { randomBytes, scryptSync, timingSafeEqual, createHash } from 'node:crypto';
import { unauthorized, forbidden } from './http.js';

const SCRYPT_KEYLEN = 64;

export function hashPassword(password) {
  const salt = randomBytes(16);
  const hash = scryptSync(password, salt, SCRYPT_KEYLEN);
  return `scrypt$${salt.toString('hex')}$${hash.toString('hex')}`;
}

export function verifyPassword(password, stored) {
  const [scheme, saltHex, hashHex] = String(stored).split('$');
  if (scheme !== 'scrypt' || !saltHex || !hashHex) return false;
  const expected = Buffer.from(hashHex, 'hex');
  const actual = scryptSync(password, Buffer.from(saltHex, 'hex'), expected.length);
  return timingSafeEqual(actual, expected);
}

const hashToken = (token) => createHash('sha256').update(token).digest('hex');

/** Creates a session and returns the bearer token. Only the token's hash is stored. */
export function createSession(db, userId) {
  const token = randomBytes(32).toString('base64url');
  db.prepare('INSERT INTO sessions (token_hash, user_id) VALUES (?, ?)').run(hashToken(token), userId);
  return token;
}

export function deleteSession(db, token) {
  db.prepare('DELETE FROM sessions WHERE token_hash = ?').run(hashToken(token));
}

export function bearerToken(req) {
  const header = req.headers.authorization ?? '';
  const m = /^Bearer\s+(\S+)$/i.exec(header);
  return m ? m[1] : null;
}

/** The signed-in user for this request, or null. Always read fresh from the database. */
export function currentUser(db, req) {
  const token = bearerToken(req);
  if (!token) return null;
  const row = db
    .prepare(
      `SELECT u.id, u.email, u.is_admin FROM sessions s JOIN users u ON u.id = s.user_id
       WHERE s.token_hash = ?`,
    )
    .get(hashToken(token));
  return row ? { id: row.id, email: row.email, isAdmin: row.is_admin === 1 } : null;
}

export function requireUser(db, req) {
  const user = currentUser(db, req);
  if (!user) throw unauthorized();
  return user;
}

export function requireAdmin(db, req) {
  const user = requireUser(db, req);
  if (!user.isAdmin) throw forbidden('Only admins can do this.');
  return user;
}
