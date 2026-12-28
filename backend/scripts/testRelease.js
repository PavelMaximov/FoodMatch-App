'use strict';

const { execFileSync } = require('node:child_process');
const { once } = require('node:events');
const assert = require('node:assert/strict');
const { createApp } = require('../dist/app/createApp');

async function main() {
  for (const script of ['testPremiumFeatureGates', 'testPremiumServices', 'testCatalogContentTranslations',
    'testShoppingContentTranslations', 'testPurchaseReadiness', 'testEntitlements']) {
    execFileSync(process.execPath, [`dist/scripts/${script}.js`], { stdio: 'inherit' });
  }
  const server = createApp().listen(0, '127.0.0.1');
  await once(server, 'listening');
  try {
    const base = `http://127.0.0.1:${server.address().port}/api`;
    assert.equal((await fetch(base + '/health')).status, 200);
    assert.equal((await fetch(base + '/dishes')).status, 401);
    assert.equal((await fetch(base + '/auth/logout', {method: 'POST'})).status, 401);
    for (const path of ['register', 'resend-verification', 'verify-email']) {
      const result = await fetch(base + '/auth/' + path, { method: 'POST' });
      assert.equal(result.status, 410);
      assert.equal((await result.json()).code, 'AUTH_CLIENT_UPDATE_REQUIRED');
    }
    const missing = await fetch(base + '/missing?code=private-marker');
    assert.equal(missing.status, 404);
    assert.doesNotMatch(await missing.text(), /private-marker/);
    console.log('PASS API health, auth boundary, retired routes and private 404');
  } finally { server.close(); }
}

main().catch(error => { console.error(error); process.exitCode = 1; });
