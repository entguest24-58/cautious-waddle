// Feature: Customer account identified by email (task_5255553336_20270101013027)
import { test, describe, beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { startStore, PASSWORD } from './helpers.js';

describe('Customer account identified by email', () => {
  let s;
  beforeEach(async () => (s = await startStore()));
  afterEach(() => s.stop());

  test('sign up with a new valid email creates an account', async () => {
    const r = await s.call('POST', '/api/auth/signup', { body: { email: 'ann@shop.com', password: PASSWORD } });
    assert.equal(r.status, 201);
    assert.equal(r.body.user.email, 'ann@shop.com');
    assert.equal(r.body.user.role, 'customer');
    assert.ok(r.body.token);
    const me = await s.call('GET', '/api/me', { token: r.body.token });
    assert.equal(me.body.user.email, 'ann@shop.com');
  });

  test('sign up with an already registered email is refused', async () => {
    await s.signup('ann@shop.com');
    const r = await s.call('POST', '/api/auth/signup', { body: { email: 'ann@shop.com', password: PASSWORD } });
    assert.equal(r.status, 409);
    assert.equal(r.body.error.code, 'email_taken');
    assert.match(r.body.error.message, /already registered/);
    assert.equal(s.countUsers('ann@shop.com'), 1);
  });

  for (const bad of ['ann.shop.com', 'ann@', '@shop.com', 'ann @shop.com', 'ann@shop', '', 42, null]) {
    test(`sign up with malformed email ${JSON.stringify(bad)} is refused`, async () => {
      const r = await s.call('POST', '/api/auth/signup', { body: { email: bad, password: PASSWORD } });
      assert.equal(r.status, 400);
      assert.equal(r.body.error.code, 'invalid_email');
      assert.equal(s.db.prepare('SELECT count(*) AS n FROM users').get().n, 0);
    });
  }

  test('email differing only in case or spaces counts as a duplicate', async () => {
    await s.signup('Ann@Shop.com');
    const r = await s.call('POST', '/api/auth/signup', { body: { email: ' ann@shop.com ', password: PASSWORD } });
    assert.equal(r.status, 409);
    assert.equal(r.body.error.code, 'email_taken');
    assert.equal(s.countUsers('ann@shop.com'), 1);
  });

  test('sign-in ignores case and spaces in the email', async () => {
    await s.signup('Ann@Shop.com');
    const r = await s.call('POST', '/api/auth/login', { body: { email: ' ANN@shop.COM ', password: PASSWORD } });
    assert.equal(r.status, 200);
    assert.equal(r.body.user.email, 'ann@shop.com');
  });

  test('simultaneous sign-ups with the same email create one account', async () => {
    const results = await Promise.all(
      Array.from({ length: 10 }, () =>
        s.call('POST', '/api/auth/signup', { body: { email: 'race@shop.com', password: PASSWORD } }),
      ),
    );
    assert.equal(results.filter((r) => r.status === 201).length, 1);
    assert.equal(results.filter((r) => r.status === 409).length, 9);
    assert.equal(s.countUsers('race@shop.com'), 1);
  });

  test('simultaneous sign-ups with case variants of one email create one account', async () => {
    const results = await Promise.all(
      ['Ann@Shop.com', ' ann@shop.com '].map((email) =>
        s.call('POST', '/api/auth/signup', { body: { email, password: PASSWORD } }),
      ),
    );
    assert.deepEqual(results.map((r) => r.status).sort(), [201, 409]);
    assert.equal(s.countUsers('ann@shop.com'), 1);
  });

  test("editing a profile to another account's email is refused", async () => {
    await s.signup('ann@shop.com');
    const b = await s.signup('bob@shop.com');
    const r = await s.call('PATCH', '/api/me', { token: b.token, body: { email: 'ANN@shop.com ' } });
    assert.equal(r.status, 409);
    assert.equal(r.body.error.code, 'email_taken');
    assert.equal((await s.call('GET', '/api/me', { token: b.token })).body.user.email, 'bob@shop.com');
    assert.equal(s.countUsers('ann@shop.com'), 1);
  });

  test('a customer can change their own email to an unused one', async () => {
    const b = await s.signup('bob@shop.com');
    const r = await s.call('PATCH', '/api/me', { token: b.token, body: { email: ' Robert@Shop.com' } });
    assert.equal(r.status, 200);
    assert.equal(r.body.user.email, 'robert@shop.com');
  });

  test('simultaneous email edits to the same address leave one account with it', async () => {
    const a = await s.signup('ann@shop.com');
    const b = await s.signup('bob@shop.com');
    const results = await Promise.all(
      [a, b].map((u) => s.call('PATCH', '/api/me', { token: u.token, body: { email: 'new@shop.com' } })),
    );
    assert.deepEqual(results.map((r) => r.status).sort(), [200, 409]);
    assert.equal(s.countUsers('new@shop.com'), 1);
    const loser = results[0].status === 409 ? a : b;
    const loserEmail = (await s.call('GET', '/api/me', { token: loser.token })).body.user.email;
    assert.equal(loserEmail, loser.email);
  });

  test("customer cannot change another customer's email", async () => {
    const a = await s.signup('ann@shop.com');
    const b = await s.signup('bob@shop.com');
    const r = await s.call('PATCH', `/api/users/${a.id}`, { token: b.token, body: { email: 'hijack@shop.com' } });
    assert.equal(r.status, 403);
    assert.equal((await s.call('GET', '/api/me', { token: a.token })).body.user.email, 'ann@shop.com');
    assert.equal(s.countUsers('hijack@shop.com'), 0);
  });

  test('sign-up requires a password of at least 8 characters', async () => {
    const r = await s.call('POST', '/api/auth/signup', { body: { email: 'ann@shop.com', password: 'short' } });
    assert.equal(r.status, 400);
    assert.equal(r.body.error.code, 'invalid_password');
    assert.equal(s.countUsers('ann@shop.com'), 0);
  });

  test('wrong password is refused at sign-in', async () => {
    await s.signup('ann@shop.com');
    const r = await s.call('POST', '/api/auth/login', { body: { email: 'ann@shop.com', password: 'wrong password' } });
    assert.equal(r.status, 401);
  });

  test('logging out ends the session', async () => {
    const a = await s.signup('ann@shop.com');
    assert.equal((await s.call('POST', '/api/auth/logout', { token: a.token })).status, 204);
    assert.equal((await s.call('GET', '/api/me', { token: a.token })).status, 401);
  });
});
