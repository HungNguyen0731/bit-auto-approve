import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, it } from 'node:test';
import { AccountStore } from './account-store.js';

describe('AccountStore session accounts', () => {
  let dir: string;
  let store: AccountStore;
  const base = { name: 'Session', authType: 'session' as const };
  beforeEach(() => { dir = fs.mkdtempSync(path.join(os.tmpdir(), 'accounts-')); store = new AccountStore(dir); });
  afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

  it('replaces cookie and CSRF together, and keeps them on a rename', () => {
    const { id } = store.save({ ...base, cookie: 'a=1', csrfToken: 'one' });
    store.save({ ...base, cookie: 'a=2', csrfToken: 'two' }, id);
    store.save({ ...base, name: 'Renamed' }, id);
    assert.deepEqual(JSON.parse(store.getCredential(id).token), { cookie: 'a=2', csrfToken: 'two' });
  });

  it('rejects half a session without touching the saved one', () => {
    const { id } = store.save({ ...base, cookie: 'a=1', csrfToken: 'one' });
    assert.throws(() => store.save({ ...base, cookie: 'a=2' }, id), /together/);
    assert.throws(() => store.save({ ...base, csrfToken: 'two' }, id), /together/);
    assert.deepEqual(JSON.parse(store.getCredential(id).token), { cookie: 'a=1', csrfToken: 'one' });
  });

  it('accepts cookies above 4 KB and still has a limit', () => {
    const cookie = `cloud.session.token=${'x'.repeat(9000)}`;
    const { id } = store.save({ ...base, cookie, csrfToken: 'one' });
    assert.equal(JSON.parse(store.getCredential(id).token).cookie, cookie);
    assert.throws(() => store.save({ ...base, cookie: 'x'.repeat(17000), csrfToken: 'one' }), /maximum 16384/);
  });
});
