# cautious-waddle

A small store API: customer accounts, admin-managed products and inventory, shopping carts, and
cash-on-delivery orders that never oversell stock.

It runs on Node.js ≥ 22.13 with **no npm dependencies**. It uses the built-in `node:http`,
`node:sqlite` and `node:test` modules.

```sh
ADMIN_EMAILS=you@example.com npm start   # http://localhost:3000
npm test
```

| Variable        | Default    | Meaning                                                                                      |
|-----------------|------------|----------------------------------------------------------------------------------------------|
| `PORT`          | `3000`     | Port to listen on                                                                            |
| `DATABASE_PATH` | `store.db` | SQLite file (`:memory:` for a throwaway store)                                               |
| `ADMIN_EMAILS`  | (empty)    | Comma-separated emails whose accounts are admins. Use it to create the first admin; admins can then promote others. |

## Conventions

- JSON in, JSON out. Signed-in requests send `Authorization: Bearer <token>`. The token comes from sign-up or sign-in.
- Money is a number in currency units with at most two decimals, e.g. `19.99`. The server stores it as integer cents, so totals are exact.
- Errors look like `{"error": {"code": "...", "message": "...", ...details}}`.
  Status codes: `400` invalid input, `401` not signed in, `403` not allowed,
  `404` not found (this includes another customer's order), `409` conflict (email taken, not enough stock).
- The server ignores any field it does not expect. A client cannot set prices, totals, payment details or the admin flag.

## Endpoints

### Accounts

| Method & path               | Who        | Body                              | Notes |
|-----------------------------|------------|-----------------------------------|-------|
| `POST /api/auth/signup`     | anyone     | `{email, password}`               | `201 {user, token}`. Emails are trimmed and lower-cased; each belongs to one account (`409 email_taken`). Password: 8–200 characters. |
| `POST /api/auth/login`      | anyone     | `{email, password}`               | `200 {user, token}` |
| `POST /api/auth/logout`     | signed in  |                                   | Ends this session |
| `GET /api/me`               | signed in  |                                   | `{user}` with `id, email, is_admin, role` |
| `PATCH /api/me`             | signed in  | `{email?, password?}`             | Changes your own profile only. `is_admin` is ignored. |
| `PATCH /api/users/:id`      | signed in  | `{email?, password?}`             | Same as `PATCH /api/me`; `403` for anyone else's id |
| `GET /api/users`            | admin      |                                   | All accounts |
| `PUT /api/users/:id/admin`  | admin      | `{is_admin: true \| false}`       | Adds or removes the admin mark. The last admin cannot be removed (`409 last_admin`). |

### Catalog and inventory

| Method & path                  | Who    | Body                        | Notes |
|--------------------------------|--------|-----------------------------|-------|
| `GET /api/products`            | anyone |                             | `{products: [{id, name, price, stock, available, availability}]}`. `availability` is `in_stock` or `out_of_stock`. |
| `GET /api/products/:id`        | anyone |                             | `{product}` |
| `POST /api/products`           | admin  | `{name, price, stock}`      | Name required; price ≥ 0; stock a whole number ≥ 0 |
| `PATCH /api/products/:id`      | admin  | `{name?, price?, stock?}`   | Any admin can change any product. One invalid field and nothing changes. |
| `PUT /api/products/:id/stock`  | admin  | `{stock}`                   | Sets the stock level |

### Cart (always the signed-in customer's own)

| Method & path                        | Body                      | Notes |
|--------------------------------------|---------------------------|-------|
| `GET /api/cart`                      |                           | `{cart: {items: [{product_id, name, unit_price, quantity, line_total, available_stock}], item_count, total}}` |
| `POST /api/cart/items`               | `{product_id, quantity}`  | Quantity ≥ 1, added to any quantity already in the cart. `409 out_of_stock` or `409 insufficient_stock` with `available`. |
| `PATCH /api/cart/items/:productId`   | `{quantity}`              | Sets the quantity (≥ 1, ≤ current stock) |
| `DELETE /api/cart/items/:productId`  |                           | Removes the item |

Cart prices always come from the current catalog. Having an item in the cart does not reserve stock.

### Orders (cash on delivery)

| Method & path              | Body                   | Notes |
|----------------------------|------------------------|-------|
| `GET /api/payment-methods` |                        | Only `cash_on_delivery` |
| `POST /api/orders`         | `{delivery_address}`   | Turns your cart into an order. `400 cart_empty`, `400 invalid_delivery_address`, or `409 insufficient_stock` with `items: [{product_id, name, requested, available}]` for every short product. |
| `GET /api/orders`          |                        | Your orders, newest first |
| `GET /api/orders/:id`      |                        | One of your orders. Another customer's order returns `404`. |

An order records each item's name and price at the time of ordering, the total, the address, and
`payment: {method: "cash_on_delivery", status: "due_on_delivery", amount_due_on_delivery}`. Later
catalog changes never alter it. After an order is placed, its quantities come off stock and the cart
is emptied.

## How the guarantees are kept

- **One account per email.** Emails are normalized (trimmed, lower-cased) in one place,
  `normalizeEmail`, and stored with a `UNIQUE` constraint. Simultaneous sign-ups or profile edits
  to the same email cannot both succeed.
- **Orders never oversell.** When an order is placed, the stock check, the deductions, the order rows
  and the cart clear-out all run in one `BEGIN IMMEDIATE` transaction. That transaction holds SQLite's
  write lock, even across several server processes that share the database file. Each deduction is
  also a conditional decrement (`WHERE stock >= quantity`), and a `CHECK (stock >= 0)` constraint
  backs it up. If any item is short, nothing is deducted. `test/inventory.test.js` fires parallel
  orders, both within one process and across two processes, and asserts that units sold never exceed
  units in stock.

## Tests

`test/` has one file per CodeValid feature, and each test is named after the scenario it covers:

| File                  | Feature |
|-----------------------|---------|
| `accounts.test.js`    | Customer account identified by email |
| `admins.test.js`      | Admin users |
| `products.test.js`    | Admin manages products and inventory; Customers browse the product catalog |
| `cart.test.js`        | Shopping cart |
| `orders.test.js`      | Place an order with cash on delivery |
| `inventory.test.js`   | Orders never exceed inventory |

`.codevalid/seed_test_cases/health_check.sh` starts the server and checks `GET /health`.
