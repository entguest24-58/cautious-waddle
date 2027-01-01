import { requireUser } from '../auth.js';
import { readJson, sendJson, notFound, conflict, idParam } from '../http.js';
import { parseQuantity, parseProductId, toMoney } from '../validate.js';
import { getProduct } from './products.js';
import { transaction } from '../db.js';

// The cart always belongs to the signed-in user: no route takes a cart or user
// id, so one customer has no way to address another customer's cart.

export function cartView(db, userId) {
  const rows = db
    .prepare(
      `SELECT c.product_id, c.quantity, p.name, p.price_cents, p.stock
       FROM cart_items c JOIN products p ON p.id = c.product_id
       WHERE c.user_id = ? ORDER BY c.added_at, c.product_id`,
    )
    .all(userId);
  let totalCents = 0;
  const items = rows.map((r) => {
    const lineCents = r.price_cents * r.quantity;
    totalCents += lineCents;
    return {
      product_id: r.product_id,
      name: r.name,
      // Always the product's current price; a price sent by the client is never used.
      unit_price: toMoney(r.price_cents),
      quantity: r.quantity,
      line_total: toMoney(lineCents),
      available_stock: r.stock,
    };
  });
  return {
    items,
    item_count: items.reduce((n, i) => n + i.quantity, 0),
    total: toMoney(totalCents),
  };
}

function checkStock(product, quantity) {
  if (product.stock === 0) {
    throw conflict('out_of_stock', `${product.name} is out of stock.`, {
      product_id: product.id,
      available: 0,
    });
  }
  if (quantity > product.stock) {
    throw conflict(
      'insufficient_stock',
      `Only ${product.stock} of ${product.name} available.`,
      { product_id: product.id, requested: quantity, available: product.stock },
    );
  }
}

export function registerCartRoutes(router, { db }) {
  router.get('/api/cart', async (req, res) => {
    const me = requireUser(db, req);
    sendJson(res, 200, { cart: cartView(db, me.id) });
  });

  // Adds a product to the cart. If it is already there the quantities are
  // added together, and the new total must still fit current stock.
  router.post('/api/cart/items', async (req, res) => {
    const me = requireUser(db, req);
    const body = await readJson(req);
    const productId = parseProductId(body.product_id);
    const quantity = parseQuantity(body.quantity ?? 1);
    transaction(db, () => {
      const product = getProduct(db, productId);
      if (!product) throw notFound('Product not found.');
      const existing = db
        .prepare('SELECT quantity FROM cart_items WHERE user_id = ? AND product_id = ?')
        .get(me.id, productId);
      const newQuantity = (existing?.quantity ?? 0) + quantity;
      checkStock(product, newQuantity);
      db.prepare(
        `INSERT INTO cart_items (user_id, product_id, quantity) VALUES (?, ?, ?)
         ON CONFLICT (user_id, product_id) DO UPDATE SET quantity = excluded.quantity`,
      ).run(me.id, productId, newQuantity);
    });
    sendJson(res, 201, { cart: cartView(db, me.id) });
  });

  router.patch('/api/cart/items/:productId', async (req, res, params) => {
    const me = requireUser(db, req);
    const productId = idParam(params.productId, 'Cart item');
    const body = await readJson(req);
    const quantity = parseQuantity(body.quantity);
    transaction(db, () => {
      const inCart = db
        .prepare('SELECT 1 FROM cart_items WHERE user_id = ? AND product_id = ?')
        .get(me.id, productId);
      if (!inCart) throw notFound('That product is not in your cart.');
      checkStock(getProduct(db, productId), quantity);
      db.prepare('UPDATE cart_items SET quantity = ? WHERE user_id = ? AND product_id = ?')
        .run(quantity, me.id, productId);
    });
    sendJson(res, 200, { cart: cartView(db, me.id) });
  });

  router.delete('/api/cart/items/:productId', async (req, res, params) => {
    const me = requireUser(db, req);
    const productId = idParam(params.productId, 'Cart item');
    const { changes } = db
      .prepare('DELETE FROM cart_items WHERE user_id = ? AND product_id = ?')
      .run(me.id, productId);
    if (changes === 0) throw notFound('That product is not in your cart.');
    sendJson(res, 200, { cart: cartView(db, me.id) });
  });
}
