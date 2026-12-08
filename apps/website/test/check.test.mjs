import { test } from 'node:test';
import assert from 'node:assert/strict';
import { checks } from '../tools/check.mjs';

for (const c of checks()) {
  test(c.name, () => assert.deepEqual(c.fn(), []));
}
