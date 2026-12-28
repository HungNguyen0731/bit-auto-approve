import { afterEach, describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import type { WorkerLogEntry } from '@bitbucket-pr-approver/shared';
import { WorkerLogStore } from './worker-log-store.js';
import { WorkerStore } from './worker-store.js';

const directories: string[] = [];
function dataDir() {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'worker-log-test-'));
  directories.push(directory);
  return directory;
}
const entry = (executionId: string, sequence: number): WorkerLogEntry => ({
  id: `${executionId}-${sequence}`, workerId: 'w1', executionId, jobId: 'job', sequence,
  status: 'MATCHING_PR', timestamp: new Date().toISOString(), matchedConditions: [],
});

afterEach(() => {
  for (const directory of directories.splice(0)) fs.rmSync(directory, { recursive: true, force: true });
});

describe('WorkerLogStore batches', () => {
  it('numbers batches rather than entries, replays safely and rejects gaps', () => {
    const store = new WorkerLogStore(dataDir());
    const items = [1, 2, 3].map((sequence) => entry('e1', sequence));
    assert.equal(store.appendBatch('w1', 'e1', 1, items).acceptedThrough, 1);
    assert.equal(store.appendBatch('w1', 'e1', 1, items).acceptedThrough, 1);
    assert.equal(store.appendBatch('w1', 'e1', 2, [entry('e1', 4), entry('e1', 5)]).acceptedThrough, 2);
    assert.throws(() => store.appendBatch('w1', 'e1', 4, [entry('e1', 6)]), /Expected log batch sequence 3/);
    assert.equal(store.query({ executionId: 'e1' }).length, 5);
  });

  it('bounds accepted sequences per worker but keeps system streams and other workers', () => {
    const directory = dataDir();
    const file = path.join(directory, 'worker-logs.json');
    const acceptedSequences: Record<string, number> = { 'w1:system-vpn': 7, 'w2:old': 5 };
    for (let index = 0; index < 5000; index++) acceptedSequences[`w1:e${index}`] = 1;
    fs.writeFileSync(file, JSON.stringify({ schemaVersion: 1, data: { entries: [], acceptedSequences } }));
    const store = new WorkerLogStore(directory);
    store.appendBatch('w1', 'e4999', 2, [entry('e4999', 2)]);
    const stored = JSON.parse(fs.readFileSync(file, 'utf8')).data.acceptedSequences;
    assert.equal(Object.keys(stored).length, 302);
    assert.equal(stored['w1:e4999'], 2);
    assert.equal(stored['w1:system-vpn'], 7);
    assert.equal(stored['w2:old'], 5);
  });
});

describe('WorkerStore offline sweep', () => {
  it('writes only when a worker actually goes offline', () => {
    const directory = dataDir();
    const file = path.join(directory, 'workers.json');
    const store = new WorkerStore(directory);
    fs.writeFileSync(file, JSON.stringify({ schemaVersion: 1, data: {
      workers: [{ id: 'w1', state: 'ONLINE', lastHeartbeatAt: '2026-01-01T00:00:00.000Z' }],
      pairingSessions: [], tokenEnvelopes: [], leases: [],
    } }));
    const before = fs.statSync(file).ino;
    assert.deepEqual(store.markOfflineBefore('2025-01-01T00:00:00.000Z'), []);
    assert.equal(fs.statSync(file).ino, before);
    assert.deepEqual(store.markOfflineBefore('2026-02-01T00:00:00.000Z'), ['w1']);
    assert.equal(store.getWorker('w1')?.state, 'OFFLINE');
  });
});
