import { requireAdmin } from '../auth.js';
import { readJson, sendJson, badRequest, notFound, idParam } from '../http.js';
import { parseName, parsePrice, parseStock, toMoney } from '../validate.js';

export const productView = (row) => ({
  id: row.id,
  name: row.name,
  price: toMoney(row.price_cents),
  stock: row.stock,
  available: row.stock > 0,
  availability: row.stock > 0 ? 'in_stock' : 'out_of_stock',
  created_by: row.created_by,
  updated_at: row.updated_at,
});

export const getProduct = (db, id) => db.prepare('SELECT * FROM products WHERE id = ?').get(id);

export function registerProductRoutes(router, { db }) {
  // The catalog: open to everyone, read fresh on every request so admin
  // changes show on the next load.
  router.get('/api/products', async (req, res) => {
    const rows = db.prepare('SELECT * FROM products ORDER BY id').all();
    sendJson(res, 200, { products: rows.map(productView) });
  });

  router.get('/api/products/:id', async (req, res, { id }) => {
    const row = getProduct(db, idParam(id, 'Product'));
    if (!row) throw notFound('Product not found.');
    sendJson(res, 200, { product: productView(row) });
  });

  router.post('/api/products', async (req, res) => {
    const admin = requireAdmin(db, req);
    const body = await readJson(req);
    const name = parseName(body.name);
    const priceCents = parsePrice(body.price);
    const stock = parseStock(body.stock);
    const { lastInsertRowid } = db
      .prepare('INSERT INTO products (name, price_cents, stock, created_by) VALUES (?, ?, ?, ?)')
      .run(name, priceCents, stock, admin.id);
    sendJson(res, 201, { product: productView(getProduct(db, Number(lastInsertRowid))) });
  });

  // Any admin can change any product, whoever created it. Every field given is
  // validated before anything is written, so a bad value changes nothing.
  router.patch('/api/products/:id', async (req, res, params) => {
    requireAdmin(db, req);
    const id = idParam(params.id, 'Product');
    const body = await readJson(req);
    const changes = {};
    if (body.name !== undefined) changes.name = parseName(body.name);
    if (body.price !== undefined) changes.price_cents = parsePrice(body.price);
    if (body.stock !== undefined) changes.stock = parseStock(body.stock);
    if (Object.keys(changes).length === 0) {
      throw badRequest('nothing_to_update', 'Send a name, price or stock to change.');
    }
    if (!getProduct(db, id)) throw notFound('Product not found.');
    const sets = Object.keys(changes).map((k) => `${k} = ?`).join(', ');
    db.prepare(
      `UPDATE products SET ${sets}, updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = ?`,
    ).run(...Object.values(changes), id);
    sendJson(res, 200, { product: productView(getProduct(db, id)) });
  });

  router.put('/api/products/:id/stock', async (req, res, params) => {
    requireAdmin(db, req);
    const id = idParam(params.id, 'Product');
    const body = await readJson(req);
    const stock = parseStock(body.stock);
    const { changes } = db
      .prepare(
        `UPDATE products SET stock = ?, updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = ?`,
      )
      .run(stock, id);
    if (changes === 0) throw notFound('Product not found.');
    sendJson(res, 200, { product: productView(getProduct(db, id)) });
  });
}
