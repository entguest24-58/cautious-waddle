// Feature: Place an order with cash on delivery (task_6762137495_20270101013031)
import { test, describe, beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { startStore } from './helpers.js';

const ADDRESS = '12 High Street, Springfield';

describe('Place an order with cash on delivery', () => {
  let s, cust;
  beforeEach(async () => {
    s = await startStore();
    cust = await s.signup('c@shop.com');
  });
  afterEach(() => s.stop());

  const order = (user = cust, body = { delivery_address: ADDRESS }) =>
    s.call('POST', '/api/orders', { token: user.token, body });
  const stock = async (id) => (await s.call('GET', `/api/products/${id}`)).body.product.stock;
  const orderCount = () => s.db.prepare('SELECT count(*) AS n FROM orders').get().n;

  test('customer places a cash on delivery order from their cart', async () => {
    const a = await s.product({ name: 'A', price: 4.5, stock: 10 });
    const b = await s.product({ name: 'B', price: 10, stock: 10 });
    await s.addToCart(cust, a.id, 2);
    await s.addToCart(cust, b.id, 1);
    const r = await order();
    assert.equal(r.status, 201);
    const o = r.body.order;
    assert.deepEqual(
      o.items.map((i) => [i.name, i.quantity, i.unit_price, i.line_total]),
      [['A', 2, 4.5, 9], ['B', 1, 10, 10]],
    );
    assert.equal(o.total, 19);
    assert.equal(o.delivery_address, ADDRESS);
    assert.deepEqual(o.payment, { method: 'cash_on_delivery', status: 'due_on_delivery', amount_due_on_delivery: 19 });
  });

  test('placing an order deducts stock and empties the cart', async () => {
    const p = await s.product({ stock: 10 });
    await s.addToCart(cust, p.id, 3);
    assert.equal((await order()).status, 201);
    assert.equal(await stock(p.id), 7);
    assert.equal((await s.call('GET', '/api/cart', { token: cust.token })).body.cart.items.length, 0);
  });

  test('order with an empty cart is refused', async () => {
    const p = await s.product({ stock: 10 });
    const r = await order();
    assert.equal(r.status, 400);
    assert.equal(r.body.error.code, 'cart_empty');
    assert.equal(orderCount(), 0);
    assert.equal(await stock(p.id), 10);
  });

  for (const body of [{}, { delivery_address: '' }, { delivery_address: '   ' }, { delivery_address: 7 }]) {
    test(`order with delivery address ${JSON.stringify(body.delivery_address)} is refused`, async () => {
      const p = await s.product({ stock: 10 });
      await s.addToCart(cust, p.id, 1);
      const r = await order(cust, body);
      assert.equal(r.status, 400);
      assert.equal(r.body.error.code, 'invalid_delivery_address');
      assert.equal(orderCount(), 0);
      assert.equal(await stock(p.id), 10);
      assert.equal((await s.call('GET', '/api/cart', { token: cust.token })).body.cart.items.length, 1);
    });
  }

  test('cash on delivery is the only payment method and no payment details are needed', async () => {
    const methods = (await s.call('GET', '/api/payment-methods')).body.payment_methods;
    assert.deepEqual(methods.map((m) => m.id), ['cash_on_delivery']);
    const p = await s.product({ stock: 1 });
    await s.addToCart(cust, p.id, 1);
    const r = await order(cust, { delivery_address: ADDRESS });
    assert.equal(r.status, 201);
    assert.equal(r.body.order.payment.method, 'cash_on_delivery');
  });

  test('customer sees their own orders', async () => {
    const p = await s.product({ price: 5, stock: 10 });
    await s.addToCart(cust, p.id, 1);
    const first = (await order()).body.order;
    await s.addToCart(cust, p.id, 2);
    const second = (await order(cust, { delivery_address: 'Office' })).body.order;
    const list = (await s.call('GET', '/api/orders', { token: cust.token })).body.orders;
    assert.deepEqual(list.map((o) => o.id), [second.id, first.id]);
    assert.deepEqual(list.map((o) => [o.total, o.delivery_address, o.payment.method]), [
      [10, 'Office', 'cash_on_delivery'],
      [5, ADDRESS, 'cash_on_delivery'],
    ]);
    assert.equal(list[0].items[0].quantity, 2);
    const one = await s.call('GET', `/api/orders/${first.id}`, { token: cust.token });
    assert.equal(one.status, 200);
    assert.equal(one.body.order.total, 5);
  });

  test('later price change does not alter a placed order', async () => {
    const admin = await s.admin();
    const p = await s.product({ name: 'Old name', price: 20, stock: 5 });
    await s.addToCart(cust, p.id, 2);
    const placed = (await order()).body.order;
    await s.call('PATCH', `/api/products/${p.id}`, { token: admin.token, body: { price: 25, name: 'New name' } });
    const after = (await s.call('GET', `/api/orders/${placed.id}`, { token: cust.token })).body.order;
    assert.equal(after.items[0].unit_price, 20);
    assert.equal(after.items[0].name, 'Old name');
    assert.equal(after.total, 40);
    assert.equal(after.payment.amount_due_on_delivery, 40);
  });

  test("customer cannot see another customer's orders", async () => {
    const p = await s.product({ stock: 5 });
    await s.addToCart(cust, p.id, 1);
    const aOrder = (await order()).body.order;
    const b = await s.signup('b@shop.com');
    const r = await s.call('GET', `/api/orders/${aOrder.id}`, { token: b.token });
    assert.equal(r.status, 404);
    assert.equal(JSON.stringify(r.body).includes(ADDRESS), false);
    assert.deepEqual((await s.call('GET', '/api/orders', { token: b.token })).body.orders, []);
  });

  test("customer cannot place an order from another customer's cart", async () => {
    const p = await s.product({ stock: 5 });
    await s.addToCart(cust, p.id, 2);
    const b = await s.signup('b@shop.com');
    const r = await order(b, { delivery_address: ADDRESS, user_id: cust.id, cart_id: cust.id });
    assert.equal(r.status, 400);
    assert.equal(r.body.error.code, 'cart_empty');
    assert.equal(orderCount(), 0);
    assert.equal((await s.call('GET', '/api/cart', { token: cust.token })).body.cart.items[0].quantity, 2);
    assert.equal(await stock(p.id), 5);
  });

  test('customer cannot set item prices or the order total', async () => {
    const p = await s.product({ price: 30, stock: 5 });
    await s.addToCart(cust, p.id, 2);
    const r = await order(cust, {
      delivery_address: ADDRESS,
      total: 1,
      items: [{ product_id: p.id, quantity: 2, unit_price: 0.5 }],
    });
    assert.equal(r.status, 201);
    assert.equal(r.body.order.items[0].unit_price, 30);
    assert.equal(r.body.order.total, 60);
  });

  test('customer cannot mark the order as paid or change what is due', async () => {
    const p = await s.product({ price: 30, stock: 5 });
    await s.addToCart(cust, p.id, 1);
    const r = await order(cust, {
      delivery_address: ADDRESS,
      payment_method: 'card',
      payment_status: 'paid',
      paid: true,
      amount_due: 0,
      payment: { method: 'card', status: 'paid', amount_due_on_delivery: 0 },
    });
    assert.equal(r.status, 201);
    assert.deepEqual(r.body.order.payment, { method: 'cash_on_delivery', status: 'due_on_delivery', amount_due_on_delivery: 30 });
  });

  test('a visitor who is not signed in cannot order or list orders', async () => {
    assert.equal((await s.call('POST', '/api/orders', { body: { delivery_address: ADDRESS } })).status, 401);
    assert.equal((await s.call('GET', '/api/orders')).status, 401);
  });
});
