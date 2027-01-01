import { requireUser } from '../auth.js';
import { readJson, sendJson, badRequest, notFound, conflict, idParam } from '../http.js';
import { parseAddress, toMoney } from '../validate.js';
import { transaction } from '../db.js';

export const PAYMENT_METHODS = [
  {
    id: 'cash_on_delivery',
    name: 'Cash on delivery',
    description: 'Pay in cash when your order is delivered. No card or online payment details are needed.',
  },
];

class StockRace extends Error {}

function orderView(db, order) {
  const items = db
    .prepare(
      `SELECT product_id, product_name, unit_price_cents, quantity FROM order_items
       WHERE order_id = ? ORDER BY rowid`,
    )
    .all(order.id)
    .map((i) => ({
      product_id: i.product_id,
      name: i.product_name,
      unit_price: toMoney(i.unit_price_cents),
      quantity: i.quantity,
      line_total: toMoney(i.unit_price_cents * i.quantity),
    }));
  return {
    id: order.id,
    status: order.status,
    items,
    total: toMoney(order.total_cents),
    delivery_address: order.delivery_address,
    payment: {
      method: order.payment_method,
      status: order.payment_status,
      amount_due_on_delivery: toMoney(order.amount_due_cents),
    },
    created_at: order.created_at,
  };
}

/**
 * Turns the customer's cart into an order. The stock check and the stock
 * deduction for every item happen in one write transaction (BEGIN IMMEDIATE),
 * so two orders can never both claim the same units. Each deduction is also a
 * conditional decrement (stock >= quantity) backed by a CHECK (stock >= 0)
 * constraint, so stock cannot go negative even if that reasoning were wrong.
 * An order is all or nothing: any shortfall rolls back every deduction.
 */
function placeOrder(db, userId, deliveryAddress) {
  return transaction(db, () => {
    const lines = db
      .prepare(
        `SELECT c.product_id, c.quantity, p.name, p.price_cents, p.stock
         FROM cart_items c JOIN products p ON p.id = c.product_id
         WHERE c.user_id = ? ORDER BY c.added_at, c.product_id`,
      )
      .all(userId);
    if (lines.length === 0) throw badRequest('cart_empty', 'Your cart is empty.');

    // Checked against stock as it is now, not as it was when items went into
    // the cart: carts do not reserve stock.
    const short = lines
      .filter((l) => l.quantity > l.stock)
      .map((l) => ({ product_id: l.product_id, name: l.name, requested: l.quantity, available: l.stock }));
    if (short.length > 0) {
      throw conflict(
        'insufficient_stock',
        'Not enough stock for: ' + short.map((s) => `${s.name} (${s.available} available)`).join(', ') + '.',
        { items: short },
      );
    }

    const decrement = db.prepare(
      `UPDATE products SET stock = stock - ?, updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
       WHERE id = ? AND stock >= ?`,
    );
    for (const l of lines) {
      if (decrement.run(l.quantity, l.product_id, l.quantity).changes !== 1) throw new StockRace();
    }

    // Prices come from the catalog at this moment; anything the client sent is ignored.
    const totalCents = lines.reduce((sum, l) => sum + l.price_cents * l.quantity, 0);
    const { lastInsertRowid } = db
      .prepare(
        `INSERT INTO orders (user_id, total_cents, delivery_address, payment_method, amount_due_cents)
         VALUES (?, ?, ?, 'cash_on_delivery', ?)`,
      )
      .run(userId, totalCents, deliveryAddress, totalCents);
    const orderId = Number(lastInsertRowid);
    const insertItem = db.prepare(
      `INSERT INTO order_items (order_id, product_id, product_name, unit_price_cents, quantity)
       VALUES (?, ?, ?, ?, ?)`,
    );
    for (const l of lines) insertItem.run(orderId, l.product_id, l.name, l.price_cents, l.quantity);
    db.prepare('DELETE FROM cart_items WHERE user_id = ?').run(userId);
    return db.prepare('SELECT * FROM orders WHERE id = ?').get(orderId);
  });
}

export function registerOrderRoutes(router, { db }) {
  router.get('/api/payment-methods', async (req, res) => {
    sendJson(res, 200, { payment_methods: PAYMENT_METHODS });
  });

  // Only delivery_address is read from the body. Item prices, totals, payment
  // method and payment status are decided by the server.
  router.post('/api/orders', async (req, res) => {
    const me = requireUser(db, req);
    const body = await readJson(req);
    const address = parseAddress(body.delivery_address);
    let order;
    try {
      order = placeOrder(db, me.id, address);
    } catch (err) {
      if (err instanceof StockRace) {
        throw conflict('insufficient_stock', 'Stock changed while placing the order. Please try again.');
      }
      throw err;
    }
    sendJson(res, 201, { order: orderView(db, order) });
  });

  router.get('/api/orders', async (req, res) => {
    const me = requireUser(db, req);
    const orders = db.prepare('SELECT * FROM orders WHERE user_id = ? ORDER BY id DESC').all(me.id);
    sendJson(res, 200, { orders: orders.map((o) => orderView(db, o)) });
  });

  // Another customer's order gets the same 404 as one that does not exist, so
  // order ids reveal nothing.
  router.get('/api/orders/:id', async (req, res, params) => {
    const me = requireUser(db, req);
    const order = db
      .prepare('SELECT * FROM orders WHERE id = ? AND user_id = ?')
      .get(idParam(params.id, 'Order'), me.id);
    if (!order) throw notFound('Order not found.');
    sendJson(res, 200, { order: orderView(db, order) });
  });
}
