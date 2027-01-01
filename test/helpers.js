import { createApp, parseAdminEmails } from '../src/app.js';

export const ADMIN_EMAIL = 'root@shop.com';
export const PASSWORD = 'correct horse battery';

/** Starts a fresh in-memory store on a random port. */
export async function startStore({ dbPath = ':memory:', adminEmails = ADMIN_EMAIL } = {}) {
  const { server, db } = createApp({ dbPath, adminEmails: parseAdminEmails(adminEmails) });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const base = `http://127.0.0.1:${server.address().port}`;

  async function call(method, path, { token, body } = {}) {
    const headers = {};
    if (token) headers.authorization = `Bearer ${token}`;
    if (body !== undefined) headers['content-type'] = 'application/json';
    const res = await fetch(base + path, {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const text = await res.text();
    return { status: res.status, body: text ? JSON.parse(text) : null };
  }

  async function signup(email, password = PASSWORD) {
    const r = await call('POST', '/api/auth/signup', { body: { email, password } });
    if (r.status !== 201) throw new Error(`signup ${email} failed: ${JSON.stringify(r.body)}`);
    return { ...r.body.user, token: r.body.token };
  }

  let adminPromise;
  const admin = () => (adminPromise ??= signup(ADMIN_EMAIL));

  async function product({ name = 'Widget', price = 10, stock = 10 } = {}, by) {
    const who = by ?? (await admin());
    const r = await call('POST', '/api/products', { token: who.token, body: { name, price, stock } });
    if (r.status !== 201) throw new Error(`create product failed: ${JSON.stringify(r.body)}`);
    return r.body.product;
  }

  async function addToCart(user, productId, quantity) {
    const r = await call('POST', '/api/cart/items', { token: user.token, body: { product_id: productId, quantity } });
    if (r.status !== 201) throw new Error(`add to cart failed: ${JSON.stringify(r.body)}`);
    return r.body.cart;
  }

  const countUsers = (email) =>
    db.prepare('SELECT count(*) AS n FROM users WHERE email = ?').get(email.trim().toLowerCase()).n;

  const stop = () => new Promise((resolve) => server.close(resolve));

  return { base, call, signup, admin, product, addToCart, countUsers, db, stop };
}
