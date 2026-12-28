import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { VersionedJsonStore } from './versioned-json-store.js';
import { WorkerLogStore } from './worker-log-store.js';
import { WorkerStore } from './worker-store.js';

const directory = () => fs.mkdtempSync(path.join(os.tmpdir(), 'json-store-'));
const beat = { state: 'ONLINE', version: '1', platform: 'darwin', architecture: 'arm64', queueDepth: 0 } as any;

function pair(dir: string) {
  const store = new WorkerStore(dir);
  const { code } = store.createPairingSession('owner', 'https://example.test');
  const { worker, credential } = store.consumePairingSession(code, {}, {
    name: 'mac', version: '1', platform: 'darwin', architecture: 'arm64',
  } as any);
  return { store, id: worker.id, credential };
}

test('store sees files replaced from outside and drops a failed write', () => {
  const file = path.join(directory(), 'a.json');
  const store = new VersionedJsonStore<{ n: number[] }>(file, 1, () => ({ n: [] }));
  store.write({ n: [1] });
  assert.deepEqual(store.read(), { n: [1] });
  fs.writeFileSync(file, JSON.stringify({ schemaVersion: 1, data: { n: [1, 2, 3] } }));
  assert.deepEqual(store.read(), { n: [1, 2, 3] });

  const data = store.read() as any;
  data.n.push(4);
  data.self = data; // Not serializable.
  assert.throws(() => store.write(data));
  assert.deepEqual(store.read(), { n: [1, 2, 3] });
});

test('unchanged heartbeats and empty token polls do not write, changes do', () => {
  const dir = directory();
  const { store, id, credential } = pair(dir);
  const file = path.join(dir, 'workers.json');
  const start = Date.now();
  store.recordHeartbeat(id, beat, new Date(start));
  const inode = () => fs.statSync(file).ino + ':' + fs.statSync(file).mtimeMs;

  const before = inode();
  store.recordHeartbeat(id, beat, new Date(start + 10_000));
  assert.equal(store.claimTokenEnvelope(id), null);
  assert.equal(inode(), before);
  // The live server still sees the newest heartbeat, so the worker stays online.
  assert.equal(store.getWorker(id)?.lastHeartbeatAt, new Date(start + 10_000).toISOString());
  assert.deepEqual(store.markOfflineBefore(new Date(start + 5_000).toISOString()), []);

  store.recordHeartbeat(id, { ...beat, state: 'PAUSED_VPN' }, new Date(start + 20_000));
  assert.equal(new WorkerStore(dir).getWorker(id)?.state, 'PAUSED_VPN');
  store.recordHeartbeat(id, { ...beat, state: 'PAUSED_VPN' }, new Date(start + 81_000));
  assert.equal(new WorkerStore(dir).getWorker(id)?.lastHeartbeatAt, new Date(start + 81_000).toISOString());
  assert.ok(new WorkerStore(dir).authenticateWorker(id, credential));
});

test('a bloated log file shrinks on the first append, for every worker', () => {
  const dir = directory();
  const file = path.join(dir, 'worker-logs.json');
  const acceptedSequences: Record<string, number> = { 'w1:system-vpn': 7, 'gone:system-vpn': 3 };
  for (let i = 0; i < 5_000; i++) { acceptedSequences[`w1:e${i}`] = 1; acceptedSequences[`gone:e${i}`] = 1; }
  fs.writeFileSync(file, JSON.stringify({ schemaVersion: 1, data: { entries: [], acceptedSequences } }));
  const store = new WorkerLogStore(dir);
  assert.equal(store.appendBatch('w1', 'e4999', 2, []).acceptedThrough, 2);
  const saved = JSON.parse(fs.readFileSync(file, 'utf8')).data.acceptedSequences;
  assert.equal(Object.keys(saved).length, 602);
  assert.equal(saved['w1:e4999'], 2);
  assert.equal(saved['w1:system-vpn'], 7);
  assert.equal(saved['gone:system-vpn'], 3);
  assert.equal(saved['gone:e4999'], 1);
  assert.equal(saved['gone:e0'], undefined);
});
