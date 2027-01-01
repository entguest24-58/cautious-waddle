// Feature: Shopping cart (task_6286530296_20270101013030)
import { test, describe, beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { startStore } from './helpers.js';

describe('Shopping cart', () => {
  let s, cust;
  beforeEach(async () => {
    s = await startStore();
    cust = await s.signup('c@shop.com');
  });
  afterEach(() => s.stop());

  const cart = async (user = cust) => (await s.call('GET', '/api/cart', { token: user.token })).body.cart;
  const add = (productId, quantity, extra = {}, user = cust) =>
    s.call('POST', '/api/cart/items', { token: user.token, body: { product_id: productId, quantity, ...extra } });
  const setQty = (productId, quantity, user = cust, extra = {}) =>
    s.call('PATCH', `/api/cart/items/${productId}`, { token: user.token, body: { quantity, ...extra } });

  test('customer adds a product to their cart', async () => {
    const p = await s.product({ stock: 5 });
    const r = await add(p.id, 1);
    assert.equal(r.status, 201);
    assert.deepEqual((await cart()).items.map((i) => [i.product_id, i.quantity]), [[p.id, 1]]);
  });

  test('a visitor who is not signed in has no cart', async () => {
    const p = await s.product();
    assert.equal((await s.call('GET', '/api/cart')).status, 401);
    assert.equal((await s.call('POST', '/api/cart/items', { body: { product_id: p.id, quantity: 1 } })).status, 401);
  });

  for (const q of [0, -1, 1.5, '2']) {
    test(`adding a product with quantity ${JSON.stringify(q)} is refused`, async () => {
      const p = await s.product();
      const r = await add(p.id, q);
      assert.equal(r.status, 400);
      assert.equal(r.body.error.code, 'invalid_quantity');
      assert.equal((await cart()).items.length, 0);
    });
  }

  test('adding a product that is already in the cart adds to its quantity', async () => {
    const p = await s.product({ stock: 5 });
    await add(p.id, 2);
    await add(p.id, 1);
    assert.equal((await cart()).items[0].quantity, 3);
  });

  test('customer changes the quantity of a cart item', async () => {
    const p = await s.product({ stock: 5 });
    await add(p.id, 1);
    const r = await setQty(p.id, 3);
    assert.equal(r.status, 200);
    assert.equal((await cart()).items[0].quantity, 3);
  });

  test('setting a quantity of zero is refused (remove the item instead)', async () => {
    const p = await s.product({ stock: 5 });
    await add(p.id, 2);
    assert.equal((await setQty(p.id, 0)).status, 400);
    assert.equal((await cart()).items[0].quantity, 2);
  });

  test('customer removes an item from the cart', async () => {
    const a = await s.product({ name: 'A', price: 2, stock: 5 });
    const b = await s.product({ name: 'B', price: 3, stock: 5 });
    await add(a.id, 1);
    await add(b.id, 2);
    const r = await s.call('DELETE', `/api/cart/items/${a.id}`, { token: cust.token });
    assert.equal(r.status, 200);
    const c = await cart();
    assert.deepEqual(c.items.map((i) => i.name), ['B']);
    assert.equal(c.total, 6);
  });

  test('cart shows unit prices, line totals and the cart total', async () => {
    const a = await s.product({ name: 'A', price: 2.5, stock: 10 });
    const b = await s.product({ name: 'B', price: 0.1, stock: 10 });
    await add(a.id, 3);
    await add(b.id, 7);
    const c = await cart();
    assert.deepEqual(
      c.items.map((i) => [i.name, i.unit_price, i.quantity, i.line_total]),
      [['A', 2.5, 3, 7.5], ['B', 0.1, 7, 0.7]],
    );
    assert.equal(c.total, 8.2); // exact: money is kept in integer cents
  });

  test('quantity above current stock is refused with the available count', async () => {
    const p = await s.product({ name: 'Lamp', stock: 5 });
    await add(p.id, 2);
    const r = await setQty(p.id, 6);
    assert.equal(r.status, 409);
    assert.equal(r.body.error.code, 'insufficient_stock');
    assert.equal(r.body.error.available, 5);
    assert.match(r.body.error.message, /Only 5 of Lamp available/);
    assert.equal((await cart()).items[0].quantity, 2);
  });

  test('adding a product above current stock is refused', async () => {
    const p = await s.product({ stock: 2 });
    const r = await add(p.id, 3);
    assert.equal(r.status, 409);
    assert.equal(r.body.error.available, 2);
    assert.equal((await cart()).items.length, 0);
  });

  test('adding more of a product already in the cart cannot exceed stock', async () => {
    const p = await s.product({ stock: 3 });
    await add(p.id, 2);
    const r = await add(p.id, 2);
    assert.equal(r.status, 409);
    assert.equal(r.body.error.available, 3);
    assert.equal((await cart()).items[0].quantity, 2);
  });

  test('quantity equal to current stock is accepted', async () => {
    const p = await s.product({ stock: 5 });
    await add(p.id, 1);
    assert.equal((await setQty(p.id, 5)).status, 200);
    assert.equal((await cart()).items[0].quantity, 5);
  });

  test("customer cannot see another customer's cart", async () => {
    const p = await s.product({ name: 'Secret', stock: 5 });
    await add(p.id, 2);
    const other = await s.signup('other@shop.com');
    const theirs = await cart(other);
    assert.equal(theirs.items.length, 0);
    assert.equal(JSON.stringify(theirs).includes('Secret'), false);
  });

  test("customer cannot change or remove items in another customer's cart", async () => {
    const p = await s.product({ stock: 5 });
    await add(p.id, 2);
    const other = await s.signup('other@shop.com');
    // Cart routes only ever act on the caller's own cart.
    assert.equal((await setQty(p.id, 4, other)).status, 404);
    assert.equal((await s.call('DELETE', `/api/cart/items/${p.id}`, { token: other.token })).status, 404);
    await add(p.id, 1, { user_id: cust.id }, other);
    assert.deepEqual((await cart()).items.map((i) => i.quantity), [2]);
    assert.deepEqual((await cart(other)).items.map((i) => i.quantity), [1]);
  });

  test('customer cannot set their own unit price for a cart item', async () => {
    const p = await s.product({ price: 50, stock: 5 });
    await add(p.id, 1, { unit_price: 1, price: 1 });
    await setQty(p.id, 2, cust, { unit_price: 1, price: 1 });
    const c = await cart();
    assert.equal(c.items[0].unit_price, 50);
    assert.equal(c.items[0].line_total, 100);
    assert.equal(c.total, 100);
  });

  test('cart uses the current product price', async () => {
    const admin = await s.admin();
    const p = await s.product({ price: 10, stock: 5 });
    await add(p.id, 2);
    await s.call('PATCH', `/api/products/${p.id}`, { token: admin.token, body: { price: 12 } });
    assert.equal((await cart()).total, 24);
  });

  test('adding a product that does not exist is a 404', async () => {
    assert.equal((await add(999, 1)).status, 404);
  });
});
