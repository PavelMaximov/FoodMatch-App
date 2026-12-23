import assert from 'node:assert/strict';
import { Request, Response } from 'express';
import { AppError } from '../core/errors/AppError';
import { errorHandler } from '../core/middleware/errorHandler';

const secret = 'internal diagnostic marker';
function responseFor(error: Error) {
  let payload: any;
  const response = {
    status(code: number) {
      return { json(body: unknown) { payload = { code, body }; } };
    },
  };
  errorHandler(error, {} as Request, response as unknown as Response, () => {});
  assert.ok(!JSON.stringify(payload).includes(secret));
  return payload;
}
const unavailable = responseFor(new AppError(secret, 503, 'ACCOUNT_DELETION_NOT_READY', { detail: secret }));
assert.equal(unavailable.code, 503);
assert.equal(unavailable.body.code, 'ACCOUNT_DELETION_NOT_READY');
assert.equal(responseFor(new Error(secret)).code, 500);
assert.equal(responseFor(new AppError('Expired', 409, 'INVITE_CODE_EXPIRED')).body.code, 'INVITE_CODE_EXPIRED');
console.log('PASS public error responses');
