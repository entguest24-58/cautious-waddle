// Feature: Orders never exceed inventory (task_3783339012_20270101013032)
import { test, describe, beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { startStore, ADMIN_EMAIL, PASSWORD } from './helpers.js';

const ADDRESS = '1 Main Road';

describe('Orders never exceed inventory', () => {
  let s;
  beforeEach(async () => (s = await startStore()));
  afterEach(() => s.stop());

  const order = (user) => s.call('POST', '/api/orders', { token: user.token, body: { delivery_address: ADDRESS } });
  const stock = async (id) => (await s.call('GET', `/api/products/${id}`)).body.product.stock;
  const orderCount = () => s.db.prepare('SELECT count(*) AS n FROM orders').get().n;
  const setStock = async (id, value) =>
    s.call('PUT', `/api/products/${id}/stock`, { token: (await s.admin()).token, body: { stock: value } });

  test('order within stock succeeds and claims stock', async () => {
    const c = await s.signup('c@shop.com');
    const p = await s.product({ stock: 10 });
    await s.addToCart(c, p.id, 4);
    assert.equal((await order(c)).status, 201);
    assert.equal(await stock(p.id), 6);
  });

  test('order exceeding stock is refused with available quantity', async () => {
    const c = await s.signup('c@shop.com');
    const p = await s.product({ name: 'Lamp', stock: 5 });
    await s.addToCart(c, p.id, 5);
    await setStock(p.id, 3);
    const r = await order(c);
    assert.equal(r.status, 409);
    assert.equal(r.body.error.code, 'insufficient_stock');
    assert.deepEqual(r.body.error.items, [{ product_id: p.id, name: 'Lamp', requested: 5, available: 3 }]);
    assert.match(r.body.error.message, /Lamp \(3 available\)/);
    assert.equal(orderCount(), 0);
    assert.equal(await stock(p.id), 3);
  });

  test('refusal names every short product in a multi-item order', async () => {
    const c = await s.signup('c@shop.com');
    const a = await s.product({ name: 'A', stock: 5 });
    const b = await s.product({ name: 'B', stock: 5 });
    await s.addToCart(c, a.id, 5);
    await s.addToCart(c, b.id, 4);
    await setStock(a.id, 2);
    await setStock(b.id, 1);
    const r = await order(c);
    assert.equal(r.status, 409);
    assert.deepEqual(r.body.error.items.map((i) => [i.name, i.available]), [['A', 2], ['B', 1]]);
    assert.equal(await stock(a.id), 2);
    assert.equal(await stock(b.id), 1);
  });

  test('ordering exactly the remaining stock leaves zero', async () => {
    const c = await s.signup('c@shop.com');
    const p = await s.product({ stock: 3 });
    await s.addToCart(c, p.id, 3);
    assert.equal((await order(c)).status, 201);
    assert.equal(await stock(p.id), 0);
    const listed = (await s.call('GET', `/api/products/${p.id}`)).body.product;
    assert.equal(listed.available, false);
  });

  test('two simultaneous orders that together exceed stock', async () => {
    const p = await s.product({ stock: 5 });
    const a = await s.signup('a@shop.com');
    const b = await s.signup('b@shop.com');
    await s.addToCart(a, p.id, 3);
    await s.addToCart(b, p.id, 3);
    const results = await Promise.all([order(a), order(b)]);
    assert.deepEqual(results.map((r) => r.status).sort(), [201, 409]);
    assert.equal(results.find((r) => r.status === 409).body.error.code, 'insufficient_stock');
    assert.equal(await stock(p.id), 2);
    assert.equal(orderCount(), 1);
  });

  test('many parallel orders never oversell', async () => {
    const START = 25;
    const p = await s.product({ stock: START });
    const customers = [];
    for (let i = 0; i < 40; i++) {
      const c = await s.signup(`c${i}@shop.com`);
      await s.addToCart(c, p.id, 1 + (i % 3)); // 1, 2 or 3 units each
      customers.push(c);
    }
    const results = await Promise.all(customers.map(order));
    const sold = results
      .filter((r) => r.status === 201)
      .reduce((n, r) => n + r.body.order.items[0].quantity, 0);
    assert.ok(results.every((r) => r.status === 201 || r.status === 409));
    assert.ok(sold <= START, `sold ${sold} of ${START}`);
    const remaining = await stock(p.id);
    assert.ok(remaining >= 0);
    assert.equal(remaining, START - sold);
  });

  test('cart does not reserve stock', async () => {
    const p = await s.product({ stock: 5 });
    const a = await s.signup('a@shop.com');
    const b = await s.signup('b@shop.com');
    await s.addToCart(a, p.id, 3);
    await s.addToCart(b, p.id, 4);
    assert.equal((await order(b)).status, 201);
    const r = await order(a);
    assert.equal(r.status, 409);
    assert.deepEqual(r.body.error.items.map((i) => [i.requested, i.available]), [[3, 1]]);
    assert.equal(await stock(p.id), 1);
  });

  test('order with one short item deducts nothing', async () => {
    const c = await s.signup('c@shop.com');
    const ok1 = await s.product({ name: 'OK1', stock: 10 });
    const ok2 = await s.product({ name: 'OK2', stock: 10 });
    const short = await s.product({ name: 'Short', stock: 10 });
    await s.addToCart(c, ok1.id, 2);
    await s.addToCart(c, ok2.id, 2);
    await s.addToCart(c, short.id, 5);
    await setStock(short.id, 4);
    const r = await order(c);
    assert.equal(r.status, 409);
    assert.deepEqual(r.body.error.items.map((i) => i.name), ['Short']);
    assert.equal(orderCount(), 0);
    assert.deepEqual([await stock(ok1.id), await stock(ok2.id), await stock(short.id)], [10, 10, 4]);
    assert.equal((await s.call('GET', '/api/cart', { token: c.token })).body.cart.items.length, 3);
  });

  test('stock lowered by admin applies at ordering time', async () => {
    const c = await s.signup('c@shop.com');
    const p = await s.product({ stock: 10 });
    await s.addToCart(c, p.id, 6);
    await setStock(p.id, 2);
    const r = await order(c);
    assert.equal(r.status, 409);
    assert.equal(r.body.error.items[0].available, 2);
    assert.equal(await stock(p.id), 2);
  });

  test("customer cannot change a product's stock level", async () => {
    const c = await s.signup('c@shop.com');
    const p = await s.product({ stock: 3 });
    await s.addToCart(c, p.id, 3);
    await setStock(p.id, 1);
    assert.equal((await s.call('PUT', `/api/products/${p.id}/stock`, { token: c.token, body: { stock: 100 } })).status, 403);
    assert.equal((await s.call('PATCH', `/api/products/${p.id}`, { token: c.token, body: { stock: 100 } })).status, 403);
    assert.equal(await stock(p.id), 1);
    assert.equal((await order(c)).status, 409);
  });

  test('the database itself refuses negative stock', async () => {
    const p = await s.product({ stock: 2 });
    assert.throws(() => s.db.prepare('UPDATE products SET stock = stock - 3 WHERE id = ?').run(p.id), /CHECK constraint failed/);
    assert.equal(await stock(p.id), 2);
  });
});

// Several server processes sharing one database file: the stock check and
// deduction must still be atomic across processes, not only within one.
describe('Orders never exceed inventory across server processes', () => {
  test('parallel orders through two processes never oversell', async () => {
    const dir = mkdtempSync(join(tmpdir(), 'store-'));
    const dbPath = join(dir, 'store.db');
    const procs = [];
    try {
      const startProc = (port) =>
        new Promise((resolve, reject) => {
          const child = spawn(process.execPath, ['--disable-warning=ExperimentalWarning', 'src/server.js'], {
            env: { ...process.env, PORT: String(port), DATABASE_PATH: dbPath, ADMIN_EMAILS: ADMIN_EMAIL },
            stdio: ['ignore', 'pipe', 'inherit'],
          });
          procs.push(child);
          child.stdout.on('data', (d) => d.toString().includes('listening') && resolve());
          child.on('exit', (code) => reject(new Error(`server exited ${code}`)));
        });
      const ports = [41000 + Math.floor(Math.random() * 5000)];
      ports.push(ports[0] + 1);
      await startProc(ports[0]);
      await startProc(ports[1]);

      const call = async (port, method, path, token, body) => {
        const res = await fetch(`http://127.0.0.1:${port}${path}`, {
          method,
          headers: { 'content-type': 'application/json', ...(token && { authorization: `Bearer ${token}` }) },
          body: body && JSON.stringify(body),
        });
        return { status: res.status, body: await res.json().catch(() => null) };
      };

      const admin = (await call(ports[0], 'POST', '/api/auth/signup', null, { email: ADMIN_EMAIL, password: PASSWORD })).body;
      const START = 15;
      const product = (await call(ports[0], 'POST', '/api/products', admin.token, { name: 'Hot', price: 1, stock: START })).body.product;
      const customers = [];
      for (let i = 0; i < 30; i++) {
        const c = (await call(ports[i % 2], 'POST', '/api/auth/signup', null, { email: `p${i}@shop.com`, password: PASSWORD })).body;
        await call(ports[i % 2], 'POST', '/api/cart/items', c.token, { product_id: product.id, quantity: 1 });
        customers.push(c);
      }
      const results = await Promise.all(
        customers.map((c, i) => call(ports[i % 2], 'POST', '/api/orders', c.token, { delivery_address: ADDRESS })),
      );
      const sold = results.filter((r) => r.status === 201).length;
      assert.ok(results.every((r) => r.status === 201 || r.status === 409), JSON.stringify(results.map((r) => r.status)));
      assert.equal(sold, START);
      const after = (await call(ports[1], 'GET', `/api/products/${product.id}`)).body.product;
      assert.equal(after.stock, 0);
    } finally {
      for (const p of procs) {
        p.removeAllListeners('exit');
        p.kill();
      }
      rmSync(dir, { recursive: true, force: true });
    }
  });
});
