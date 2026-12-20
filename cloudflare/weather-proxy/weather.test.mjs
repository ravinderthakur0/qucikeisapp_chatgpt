import test from 'node:test';
import assert from 'node:assert/strict';
import {expires, point} from './worker.mjs';

test('canonical coordinates are truncated toward zero', () => {
  assert.deepEqual(point(new URL('https://test.example/?lat=5.123499&lon=-0.00019')), ['5.1234', '-0.0001']);
  assert.equal(point(new URL('https://test.example/?lat=91&lon=0')), null);
});

test('upstream expiry and cache age are respected', () => {
  const now = Date.UTC(2026, 11, 20);
  const headers = new Headers({'Cache-Control': 'public, max-age=3600', Age: '600',
    Expires: new Date(now + 4000000).toUTCString()});
  assert.equal(expires(headers, now), now + 4000000);
  headers.delete('Expires');
  assert.equal(expires(headers, now), now + 3000000);
});
