// Features: Admin manages products and inventory (task_6929970949_20270101013029)
//           Customers browse the product catalog (task_3648413156_20270101013029)
import { test, describe, beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { startStore } from './helpers.js';

describe('Admin manages products and inventory', () => {
  let s;
  beforeEach(async () => (s = await startStore()));
  afterEach(() => s.stop());

  const productCount = () => s.db.prepare('SELECT count(*) AS n FROM products').get().n;
  const create = async (body) => s.call('POST', '/api/products', { token: (await s.admin()).token, body });

  test('admin creates a product with name, price and stock', async () => {
    const r = await create({ name: 'Teapot', price: 19.99, stock: 7 });
    assert.equal(r.status, 201);
    assert.deepEqual(
      [r.body.product.name, r.body.product.price, r.body.product.stock],
      ['Teapot', 19.99, 7],
    );
    const read = (await s.call('GET', `/api/products/${r.body.product.id}`)).body.product;
    assert.deepEqual([read.name, read.price, read.stock], ['Teapot', 19.99, 7]);
  });

  const refused = [
    ['no name', { price: 5, stock: 1 }, 'invalid_name'],
    ['blank name', { name: '   ', price: 5, stock: 1 }, 'invalid_name'],
    ['negative price', { name: 'X', price: -1, stock: 1 }, 'invalid_price'],
    ['price as a string', { name: 'X', price: '5', stock: 1 }, 'invalid_price'],
    ['no price', { name: 'X', stock: 1 }, 'invalid_price'],
    ['negative stock', { name: 'X', price: 5, stock: -1 }, 'invalid_stock'],
    ['fractional stock', { name: 'X', price: 5, stock: 2.5 }, 'invalid_stock'],
    ['no stock', { name: 'X', price: 5 }, 'invalid_stock'],
  ];
  for (const [label, body, code] of refused) {
    test(`product with ${label} is refused`, async () => {
      const r = await create(body);
      assert.equal(r.status, 400);
      assert.equal(r.body.error.code, code);
      assert.equal(productCount(), 0);
    });
  }

  test('product with zero stock and zero price is accepted', async () => {
    const r = await create({ name: 'Freebie', price: 0, stock: 0 });
    assert.equal(r.status, 201);
    assert.equal(r.body.product.price, 0);
    assert.equal(r.body.product.stock, 0);
  });

  test("admin changes a product's name, price and stock", async () => {
    const admin = await s.admin();
    const p = await s.product({ name: 'Old', price: 10, stock: 1 });
    const r = await s.call('PATCH', `/api/products/${p.id}`, { token: admin.token, body: { name: 'New', price: 12.25, stock: 40 } });
    assert.equal(r.status, 200);
    const read = (await s.call('GET', `/api/products/${p.id}`)).body.product;
    assert.deepEqual([read.name, read.price, read.stock], ['New', 12.25, 40]);
  });

  test('admin changes a product created by another admin', async () => {
    const a = await s.admin();
    const b = await s.signup('b@shop.com');
    await s.call('PUT', `/api/users/${b.id}/admin`, { token: a.token, body: { is_admin: true } });
    const p = await s.product({ name: 'By A', price: 1, stock: 1 }, a);
    const r = await s.call('PATCH', `/api/products/${p.id}`, { token: b.token, body: { name: 'By B', price: 2, stock: 3 } });
    assert.equal(r.status, 200);
    assert.deepEqual([r.body.product.name, r.body.product.price, r.body.product.stock], ['By B', 2, 3]);
  });

  test('changing stock below zero is refused', async () => {
    const admin = await s.admin();
    const p = await s.product({ stock: 4 });
    for (const [method, path] of [['PATCH', `/api/products/${p.id}`], ['PUT', `/api/products/${p.id}/stock`]]) {
      const r = await s.call(method, path, { token: admin.token, body: { stock: -1 } });
      assert.equal(r.status, 400);
    }
    assert.equal((await s.call('GET', `/api/products/${p.id}`)).body.product.stock, 4);
  });

  test('an invalid field in an edit changes nothing', async () => {
    const admin = await s.admin();
    const p = await s.product({ name: 'Keep', price: 10, stock: 4 });
    const r = await s.call('PATCH', `/api/products/${p.id}`, { token: admin.token, body: { name: 'Changed', stock: -5 } });
    assert.equal(r.status, 400);
    const read = (await s.call('GET', `/api/products/${p.id}`)).body.product;
    assert.equal(read.name, 'Keep');
  });

  test('customer cannot create a product', async () => {
    const cust = await s.signup('c@shop.com');
    const r = await s.call('POST', '/api/products', { token: cust.token, body: { name: 'X', price: 1, stock: 1 } });
    assert.equal(r.status, 403);
    assert.equal((await s.call('GET', '/api/products')).body.products.length, 0);
  });

  test("customer cannot change a product's price or stock", async () => {
    const p = await s.product({ name: 'Lamp', price: 30, stock: 5 });
    const cust = await s.signup('c@shop.com');
    const r = await s.call('PATCH', `/api/products/${p.id}`, { token: cust.token, body: { price: 1, stock: 100 } });
    assert.equal(r.status, 403);
    const read = (await s.call('GET', `/api/products/${p.id}`)).body.product;
    assert.deepEqual([read.name, read.price, read.stock], ['Lamp', 30, 5]);
  });

  test('editing a product that does not exist is a 404', async () => {
    const admin = await s.admin();
    const r = await s.call('PATCH', '/api/products/999', { token: admin.token, body: { stock: 1 } });
    assert.equal(r.status, 404);
  });
});

describe('Customers browse the product catalog', () => {
  let s;
  beforeEach(async () => (s = await startStore()));
  afterEach(() => s.stop());

  const catalog = async (token) => (await s.call('GET', '/api/products', { token })).body.products;
  const byId = (list, id) => list.find((p) => p.id === id);

  test('customer sees all admin-added products with name, price and availability', async () => {
    await s.product({ name: 'A', price: 1, stock: 3 });
    await s.product({ name: 'B', price: 2.5, stock: 0 });
    await s.product({ name: 'C', price: 0, stock: 1 });
    const cust = await s.signup('c@shop.com');
    const list = await catalog(cust.token);
    assert.deepEqual(
      list.map((p) => [p.name, p.price, p.available]),
      [['A', 1, true], ['B', 2.5, false], ['C', 0, true]],
    );
  });

  test('zero-stock product shown as out of stock', async () => {
    const p = await s.product({ stock: 0 });
    const item = byId(await catalog(), p.id);
    assert.equal(item.available, false);
    assert.equal(item.availability, 'out_of_stock');
  });

  test('product with stock of one shown as available', async () => {
    const p = await s.product({ stock: 1 });
    const item = byId(await catalog(), p.id);
    assert.equal(item.available, true);
    assert.equal(item.availability, 'in_stock');
  });

  test('new product appears on next catalog load', async () => {
    assert.equal((await catalog()).length, 0);
    const p = await s.product({ name: 'Fresh', price: 3, stock: 2 });
    const item = byId(await catalog(), p.id);
    assert.deepEqual([item.name, item.price, item.available], ['Fresh', 3, true]);
  });

  test('price change shows on next catalog load', async () => {
    const admin = await s.admin();
    const p = await s.product({ price: 20 });
    assert.equal(byId(await catalog(), p.id).price, 20);
    await s.call('PATCH', `/api/products/${p.id}`, { token: admin.token, body: { price: 25 } });
    assert.equal(byId(await catalog(), p.id).price, 25);
  });

  test('stock change updates availability on next catalog load', async () => {
    const admin = await s.admin();
    const inStock = await s.product({ name: 'In', stock: 5 });
    const outOfStock = await s.product({ name: 'Out', stock: 0 });
    await s.call('PUT', `/api/products/${inStock.id}/stock`, { token: admin.token, body: { stock: 0 } });
    await s.call('PUT', `/api/products/${outOfStock.id}/stock`, { token: admin.token, body: { stock: 8 } });
    const list = await catalog();
    assert.equal(byId(list, inStock.id).available, false);
    assert.equal(byId(list, outOfStock.id).available, true);
  });

  test('customer cannot add an out-of-stock product to a cart', async () => {
    const p = await s.product({ stock: 0 });
    const cust = await s.signup('c@shop.com');
    const r = await s.call('POST', '/api/cart/items', { token: cust.token, body: { product_id: p.id, quantity: 1 } });
    assert.equal(r.status, 409);
    assert.equal(r.body.error.code, 'out_of_stock');
    assert.equal((await s.call('GET', '/api/cart', { token: cust.token })).body.cart.items.length, 0);
  });

  test('customer cannot create a product', async () => {
    const cust = await s.signup('c@shop.com');
    await s.call('POST', '/api/products', { token: cust.token, body: { name: 'X', price: 1, stock: 1 } });
    assert.equal((await catalog()).length, 0);
  });

  test("customer cannot change a product's price or details", async () => {
    const p = await s.product({ name: 'Orig', price: 9 });
    const cust = await s.signup('c@shop.com');
    const r = await s.call('PATCH', `/api/products/${p.id}`, { token: cust.token, body: { name: 'Mine', price: 1 } });
    assert.equal(r.status, 403);
    const item = byId(await catalog(), p.id);
    assert.deepEqual([item.name, item.price], ['Orig', 9]);
  });

  test("customer cannot change a product's stock", async () => {
    const p = await s.product({ stock: 0 });
    const cust = await s.signup('c@shop.com');
    assert.equal((await s.call('PUT', `/api/products/${p.id}/stock`, { token: cust.token, body: { stock: 10 } })).status, 403);
    assert.equal((await s.call('PATCH', `/api/products/${p.id}`, { token: cust.token, body: { stock: 10 } })).status, 403);
    assert.equal(byId(await catalog(), p.id).available, false);
    const add = await s.call('POST', '/api/cart/items', { token: cust.token, body: { product_id: p.id, quantity: 1 } });
    assert.equal(add.status, 409);
  });
});
