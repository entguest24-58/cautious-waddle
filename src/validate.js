import { badRequest } from './http.js';

// Deliberately simple: one @, something on each side, a dot in the domain, no spaces.
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const MAX_INT = 1_000_000_000;

/** Emails are compared ignoring case and surrounding spaces. This is the one place that decides how. */
export function normalizeEmail(value) {
  return typeof value === 'string' ? value.trim().toLowerCase() : value;
}

export function parseEmail(value) {
  const email = normalizeEmail(value);
  if (typeof email !== 'string' || email.length > 254 || !EMAIL_RE.test(email)) {
    throw badRequest('invalid_email', 'Enter a valid email address, such as ann@shop.com.');
  }
  return email;
}

export function parsePassword(value) {
  if (typeof value !== 'string' || value.length < 8 || value.length > 200) {
    throw badRequest('invalid_password', 'Password must be between 8 and 200 characters.');
  }
  return value;
}

export function parseName(value) {
  if (typeof value !== 'string' || value.trim().length === 0) {
    throw badRequest('invalid_name', 'Product name is required.');
  }
  if (value.trim().length > 200) throw badRequest('invalid_name', 'Product name is too long.');
  return value.trim();
}

/** Price as a number in currency units with at most 2 decimals; returned as integer cents. */
export function parsePrice(value) {
  if (typeof value !== 'number' || !Number.isFinite(value) || value < 0) {
    throw badRequest('invalid_price', 'Price must be a number that is zero or more.');
  }
  const cents = Math.round(value * 100);
  if (Math.abs(cents - value * 100) > 1e-6 || cents > MAX_INT) {
    throw badRequest('invalid_price', 'Price must have at most two decimal places.');
  }
  return cents;
}

export function parseStock(value) {
  if (typeof value !== 'number' || !Number.isInteger(value) || value < 0 || value > MAX_INT) {
    throw badRequest('invalid_stock', 'Stock must be a whole number that is zero or more.');
  }
  return value;
}

export function parseQuantity(value) {
  if (typeof value !== 'number' || !Number.isInteger(value) || value < 1 || value > MAX_INT) {
    throw badRequest('invalid_quantity', 'Quantity must be a whole number of one or more.');
  }
  return value;
}

export function parseProductId(value) {
  if (typeof value !== 'number' || !Number.isInteger(value) || value < 1) {
    throw badRequest('invalid_product_id', 'product_id must be a product id.');
  }
  return value;
}

export function parseAddress(value) {
  if (typeof value !== 'string' || value.trim().length === 0) {
    throw badRequest('invalid_delivery_address', 'A delivery address is required.');
  }
  if (value.trim().length > 1000) throw badRequest('invalid_delivery_address', 'Delivery address is too long.');
  return value.trim();
}

export const toMoney = (cents) => cents / 100;
