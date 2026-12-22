// Local HTTP checks: no database, auth provider or image hosting calls.
require('ts-node/register');
const assert = require('node:assert/strict');
const express = require('express');
const { requestTiming } = require('../src/core/middleware/requestTiming');
const { imageUpload, mapMulterError, requireUploadedImage } = require('../src/modules/uploads/middleware/uploadMiddleware');

const { coupleJoinRateLimiter } = require('../src/core/middleware/rateLimiters');
const { noStore } = require('../src/core/middleware/noStore');
const { generateInviteCode } = require('../src/core/utils/inviteCode');

async function main() {
  const app = express();
  const logs = [];
  const log = console.log;
  console.log = line => logs.push(String(line));
  app.use(requestTiming);
  const routes = express.Router();
  app.use(express.json({ limit: '200kb' }));
  app.use(express.urlencoded({ extended: false, limit: '50kb' }));
  routes.post('/echo', (req, res) => res.json(req.body));
  routes.post('/upload', imageUpload.single('file'), (req, res) => {
    const file = requireUploadedImage(req.file);
    res.json({ size: file.size, name: file.originalname });
  });
  // The stub supplies trusted test identities without calling the auth provider.
  routes.post('/join/:account', (req, _res, next) => {
    req.userId = req.params.account;
    next();
  }, noStore, coupleJoinRateLimiter, (_req, res) => res.sendStatus(204));
  app.use('/api', routes);
  app.use((error, _req, res, _next) => {
    const mapped = mapMulterError(error);
    res.status(mapped.statusCode || mapped.status || 400).json({ code: mapped.code });
  });
  const server = app.listen(0, '127.0.0.1');
  await new Promise(resolve => server.once('listening', resolve));
  const url = `http://127.0.0.1:${server.address().port}/api`;
  async function upload(name, type, size) {
    const form = new FormData();
    form.append('file', new Blob([new Uint8Array(size)], { type }), name);
    return fetch(`${url}/upload`, { method: 'POST', body: form });
  }
  try {
    let response = await fetch(`${url}/echo`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ name: 'dish' }) });
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { name: 'dish' });
    response = await fetch(`${url}/echo`, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: 'name=Soup&tag=a&tag=b' });
    assert.deepEqual(await response.json(), { name: 'Soup', tag: ['a', 'b'] });
    response = await fetch(`${url}/echo`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ value: 'x'.repeat(201 * 1024) }) });
    assert.equal(response.status, 413);
    for (const [name, type] of [['dish.jpg', 'image/jpeg'], ['dish.png', 'image/png'], ['dish.webp', 'image/webp']]) {
      response = await upload(name, type, 16);
      assert.equal(response.status, 200);
      assert.deepEqual(await response.json(), { size: 16, name });
    }
    response = await upload('dish.txt', 'text/plain', 16);
    assert.equal(response.status, 400);
    assert.equal((await response.json()).code, 'INVALID_IMAGE_TYPE');
    response = await upload('large.png', 'image/png', 5 * 1024 * 1024 + 1);
    assert.equal(response.status, 413);
    assert.equal((await response.json()).code, 'IMAGE_TOO_LARGE');
    response = await fetch(`${url}/echo?code=example-recovery-value`, {
      method: 'POST',
      headers: { Authorization: 'Bearer example-header-value', 'Content-Type': 'application/json' },
      body: JSON.stringify({ password: 'example-body-value' }),
    });
    assert.equal(response.status, 200);
    assert.match(generateInviteCode(), /^[A-HJ-NP-Z2-9]{6}$/);
    for (let attempt = 0; attempt < 10; attempt++) {
      const allowed = await fetch(`${url}/join/test-account-a`, { method: 'POST' });
      assert.equal(allowed.status, 204);
      assert.match(allowed.headers.get('cache-control'), /no-store/);
    }
    const limited = await fetch(`${url}/join/test-account-a`, { method: 'POST' });
    assert.equal(limited.status, 429);
    assert.equal((await limited.json()).code, 'RATE_LIMITED');
    const otherAccount = await fetch(`${url}/join/test-account-b`, { method: 'POST' });
    assert.equal(otherAccount.status, 204);
    assert(logs.some(line => line.includes('POST /api/join/:account 204')));
    assert(logs.some(line => line.includes('POST /api/echo 200')));
    for (const value of ['example-recovery-value', 'example-header-value', 'example-body-value', 'test-account-a']) {
      assert(logs.every(line => !line.includes(value)));
    }
    log('PASS HTTP compatibility, metadata-only request logging and account-scoped invitation limits');
  } finally {
    console.log = log;
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
  }
}
main().catch(error => { console.error(error); process.exitCode = 1; });
