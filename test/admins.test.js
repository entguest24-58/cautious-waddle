// Feature: Admin users (task_7099898546_20270101013028)
import { test, describe, beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { startStore } from './helpers.js';

describe('Admin users', () => {
  let s;
  beforeEach(async () => (s = await startStore()));
  afterEach(() => s.stop());

  const productCount = () => s.db.prepare('SELECT count(*) AS n FROM products').get().n;

  test('an ADMIN_EMAILS account is an admin', async () => {
    const admin = await s.admin();
    assert.equal(admin.is_admin, true);
    assert.equal(admin.role, 'admin');
  });

  test('admin creates a product and changes its stock', async () => {
    const admin = await s.admin();
    const created = await s.call('POST', '/api/products', {
      token: admin.token, body: { name: 'Kettle', price: 24.5, stock: 3 },
    });
    assert.equal(created.status, 201);
    assert.equal(created.body.product.name, 'Kettle');
    const id = created.body.product.id;
    const changed = await s.call('PUT', `/api/products/${id}/stock`, { token: admin.token, body: { stock: 12 } });
    assert.equal(changed.status, 200);
    assert.equal(changed.body.product.stock, 12);
    assert.equal((await s.call('GET', `/api/products/${id}`)).body.product.stock, 12);
  });

  test('admin marks another user as admin; both keep admin abilities', async () => {
    const admin = await s.admin();
    const cust = await s.signup('cust@shop.com');
    const r = await s.call('PUT', `/api/users/${cust.id}/admin`, { token: admin.token, body: { is_admin: true } });
    assert.equal(r.status, 200);
    assert.equal(r.body.user.is_admin, true);
    // The promoted account now manages products, with its existing session.
    const p = await s.call('POST', '/api/products', { token: cust.token, body: { name: 'Mug', price: 5, stock: 2 } });
    assert.equal(p.status, 201);
    // The original admin still can too.
    const p2 = await s.call('PUT', `/api/products/${p.body.product.id}/stock`, { token: admin.token, body: { stock: 9 } });
    assert.equal(p2.status, 200);
  });

  test('two admins both manage products and stock', async () => {
    const a = await s.admin();
    const b = await s.signup('second@shop.com');
    await s.call('PUT', `/api/users/${b.id}/admin`, { token: a.token, body: { is_admin: true } });
    const pa = await s.product({ name: 'From A', stock: 1 }, a);
    const pb = await s.product({ name: 'From B', stock: 1 }, b);
    assert.equal((await s.call('PATCH', `/api/products/${pb.id}`, { token: a.token, body: { stock: 4 } })).status, 200);
    assert.equal((await s.call('PATCH', `/api/products/${pa.id}`, { token: b.token, body: { stock: 6 } })).status, 200);
    const list = (await s.call('GET', '/api/products')).body.products;
    assert.deepEqual(list.map((p) => p.stock), [6, 4]);
  });

  test('customer can still browse products', async () => {
    const p = await s.product({ name: 'Lamp' });
    const cust = await s.signup('cust@shop.com');
    const list = await s.call('GET', '/api/products', { token: cust.token });
    assert.equal(list.status, 200);
    assert.equal(list.body.products[0].name, 'Lamp');
    const one = await s.call('GET', `/api/products/${p.id}`, { token: cust.token });
    assert.equal(one.body.product.name, 'Lamp');
  });

  test('customer cannot create or change products or stock', async () => {
    const p = await s.product({ name: 'Lamp', price: 30, stock: 5 });
    const cust = await s.signup('cust@shop.com');
    const attempts = [
      ['POST', '/api/products', { name: 'Fake', price: 1, stock: 1 }],
      ['PATCH', `/api/products/${p.id}`, { name: 'Hacked', price: 0 }],
      ['PUT', `/api/products/${p.id}/stock`, { stock: 999 }],
    ];
    for (const [method, path, body] of attempts) {
      const r = await s.call(method, path, { token: cust.token, body });
      assert.equal(r.status, 403, `${method} ${path}`);
    }
    assert.equal(productCount(), 1);
    const after = (await s.call('GET', `/api/products/${p.id}`)).body.product;
    assert.deepEqual([after.name, after.price, after.stock], ['Lamp', 30, 5]);
  });

  test('visitor not signed in cannot create or change products or stock', async () => {
    const p = await s.product({ name: 'Lamp', price: 30, stock: 5 });
    const attempts = [
      ['POST', '/api/products', { name: 'Fake', price: 1, stock: 1 }],
      ['PATCH', `/api/products/${p.id}`, { name: 'Hacked' }],
      ['PUT', `/api/products/${p.id}/stock`, { stock: 999 }],
    ];
    for (const [method, path, body] of attempts) {
      assert.equal((await s.call(method, path, { body })).status, 401, `${method} ${path}`);
      assert.equal((await s.call(method, path, { body, token: 'not-a-real-token' })).status, 401);
    }
    assert.equal(productCount(), 1);
    const after = (await s.call('GET', `/api/products/${p.id}`)).body.product;
    assert.deepEqual([after.name, after.price, after.stock], ['Lamp', 30, 5]);
  });

  test('customer cannot mark an account as admin', async () => {
    const other = await s.signup('other@shop.com');
    const cust = await s.signup('cust@shop.com');
    for (const target of [other, cust]) {
      const r = await s.call('PUT', `/api/users/${target.id}/admin`, { token: cust.token, body: { is_admin: true } });
      assert.equal(r.status, 403);
    }
    const admins = s.db.prepare('SELECT count(*) AS n FROM users WHERE is_admin = 1').get().n;
    assert.equal(admins, 0);
  });

  test('customer cannot set the admin flag on their own account', async () => {
    const cust = await s.signup('cust@shop.com');
    const r = await s.call('PATCH', '/api/me', { token: cust.token, body: { email: 'cust@shop.com', is_admin: true, role: 'admin' } });
    assert.equal(r.status, 200);
    assert.equal(r.body.user.is_admin, false);
    const p = await s.call('POST', '/api/products', { token: cust.token, body: { name: 'X', price: 1, stock: 1 } });
    assert.equal(p.status, 403);
    // Sign-up ignores an admin flag too.
    const r2 = await s.call('POST', '/api/auth/signup', { body: { email: 'sneaky@shop.com', password: 'password123', is_admin: true } });
    assert.equal(r2.body.user.is_admin, false);
  });

  test('the last admin cannot be removed', async () => {
    const admin = await s.admin();
    const r = await s.call('PUT', `/api/users/${admin.id}/admin`, { token: admin.token, body: { is_admin: false } });
    assert.equal(r.status, 409);
    assert.equal(r.body.error.code, 'last_admin');
  });

  test('a removed admin loses admin abilities immediately', async () => {
    const a = await s.admin();
    const b = await s.signup('second@shop.com');
    await s.call('PUT', `/api/users/${b.id}/admin`, { token: a.token, body: { is_admin: true } });
    await s.call('PUT', `/api/users/${b.id}/admin`, { token: a.token, body: { is_admin: false } });
    const p = await s.call('POST', '/api/products', { token: b.token, body: { name: 'X', price: 1, stock: 1 } });
    assert.equal(p.status, 403);
  });
});
