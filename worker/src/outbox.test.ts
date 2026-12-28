import { afterEach, describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import type { LogBatchRequest, WorkerLogEntry } from '@bitbucket-pr-approver/shared';
import { WorkerOutbox, createOutboxFlusher } from './outbox.js';
import { WorkerLogStore } from '../../backend/src/services/worker-log-store.js';

const directories: string[] = [];
function createOutbox() {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'outbox-test-'));
  directories.push(directory);
  const file = path.join(directory, 'outbox.json');
  return { outbox: new WorkerOutbox(file), file };
}
const entry = (sequence: number, executionId = 'exec-1'): WorkerLogEntry => ({
  id: `${executionId}-${sequence}`, workerId: 'worker-1', executionId, jobId: 'job-1', sequence,
  status: 'MATCHING_PR', timestamp: new Date().toISOString(), matchedConditions: [],
});

afterEach(() => {
  for (const directory of directories.splice(0)) fs.rmSync(directory, { recursive: true, force: true });
});

/** The real log store, optionally losing the response after storing a batch. */
function createServer() {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'outbox-server-'));
  directories.push(directory);
  const store = new WorkerLogStore(directory);
  const batches: Array<[string, number, number]> = [];
  const server = {
    store, batches, loseResponses: 0, down: false,
    ids: (executionId: string) => store.query({ executionId, limit: 300 }).map((item) => item.id).sort(),
    async sendLogs(id: string, batch: LogBatchRequest) {
      await new Promise((resolve) => setTimeout(resolve, 10));
      if (server.down) throw new Error('HTTP 503');
      assert.ok(batch.items.length <= 50);
      const response = store.appendBatch('worker-1', id, batch.sequence, batch.items);
      batches.push([id, batch.sequence, batch.items.length]);
      if (server.loseResponses-- > 0) throw new Error('response lost');
      return response;
    },
  };
  return server;
}
const ids = (from: number, to: number, executionId = 'exec-1') =>
  Array.from({ length: to - from + 1 }, (_, index) => `${executionId}-${from + index}`).sort();

describe('Outbox flusher', () => {
  it('sends entries added during a request as one batch, without overlapping requests', async () => {
    const { outbox } = createOutbox();
    const server = createServer();
    let inFlight = 0;
    const flush = createOutboxFlusher(outbox, { async sendLogs(id, batch) {
      assert.equal(++inFlight, 1);
      try { return await server.sendLogs(id, batch); } finally { inFlight--; }
    } });
    outbox.append([entry(1)]);
    const first = flush();
    for (let sequence = 2; sequence <= 70; sequence++) {
      outbox.append([entry(sequence)]);
      void flush();
    }
    await first;
    assert.deepEqual(server.batches, [['exec-1', 1, 1], ['exec-1', 2, 50], ['exec-1', 3, 19]]);
    assert.deepEqual(server.ids('exec-1'), ids(1, 70));
    assert.equal(outbox.size(), 0);
  });

  it('keeps numbering batches after the outbox was drained mid-execution', async () => {
    const { outbox } = createOutbox();
    const server = createServer();
    const flush = createOutboxFlusher(outbox, server);
    for (const range of [[1, 3], [4, 9], [10, 10]]) {
      for (let sequence = range[0]; sequence <= range[1]; sequence++) outbox.append([entry(sequence)]);
      await flush();
    }
    assert.deepEqual(server.batches.map(([, sequence]) => sequence), [1, 2, 3, 4]);
    assert.deepEqual(server.ids('exec-1'), ids(1, 10));
  });

  it('resends the identical batch after a lost response, also across a restart', async () => {
    const { outbox, file } = createOutbox();
    const server = createServer();
    outbox.append([entry(1)]);
    await createOutboxFlusher(outbox, server)();
    outbox.append([entry(2), entry(3)]);
    server.loseResponses = 1;
    await assert.rejects(createOutboxFlusher(outbox, server)(), /response lost/);
    outbox.append([entry(4), entry(5)]);
    const restarted = new WorkerOutbox(file);
    await createOutboxFlusher(restarted, server)();
    assert.deepEqual(server.batches.map(([, sequence, count]) => [sequence, count]), [[1, 1], [2, 2], [2, 2], [3, 2]]);
    assert.deepEqual(server.ids('exec-1'), ids(1, 5));
    assert.equal(restarted.size(), 0);
  });

  it('keeps entries while the control plane is down', async () => {
    const { outbox } = createOutbox();
    const server = createServer();
    const flush = createOutboxFlusher(outbox, server);
    server.down = true;
    outbox.append([entry(1), entry(2)]);
    await assert.rejects(flush(), /503/);
    assert.equal(outbox.size(), 2);
    server.down = false;
    await flush();
    assert.deepEqual(server.ids('exec-1'), ids(1, 2));
  });

  it('takes over an outbox of the previous version, even if its first entry was already stored', async () => {
    for (const alreadyStored of [false, true]) {
      const { outbox, file } = createOutbox();
      const server = createServer();
      for (let sequence = 1; sequence <= (alreadyStored ? 3 : 2); sequence++) {
        server.store.appendBatch('worker-1', 'exec-1', sequence, [entry(sequence)]);
      }
      fs.writeFileSync(file, JSON.stringify({
        entries: [3, 4, 5, 6].map((sequence) => entry(sequence)), lastSequences: { 'exec-1': 6, 'system-vpn': 4 },
      }));
      await createOutboxFlusher(outbox, server)();
      assert.deepEqual(server.ids('exec-1'), ids(1, 6));
      assert.equal(outbox.nextSequence('system-vpn'), 5);
    }
  });

  it('does not lose entries when the control plane already used a higher batch number', async () => {
    const { outbox } = createOutbox();
    const server = createServer();
    for (const sequence of [1, 2, 3]) server.store.appendBatch('worker-1', 'exec-1', sequence, []);
    outbox.append([entry(1), entry(2)]);
    await createOutboxFlusher(outbox, server)();
    assert.deepEqual(server.ids('exec-1'), ids(1, 2));
  });

  it('keeps system streams numbered by entry and bounds what it remembers', async () => {
    const { outbox, file } = createOutbox();
    const server = createServer();
    const flush = createOutboxFlusher(outbox, server);
    for (let run = 1; run <= 30; run++) {
      const sequence = outbox.nextSequence('system-vpn');
      assert.equal(sequence, run);
      outbox.append([entry(1, `e${run}`), entry(2, `e${run}`), entry(sequence, 'system-vpn')]);
      await flush();
      assert.equal(server.ids(`e${run}`).length, 2);
    }
    assert.equal(server.ids('system-vpn').length, 30);
    const stored = JSON.parse(fs.readFileSync(file, 'utf8'));
    assert.deepEqual(stored.lastSequences, { 'system-vpn': 30 });
    assert.equal(Object.keys(stored.acceptedBatches).length, 20);
  });

  it('never trims the batch being sent', () => {
    const { outbox } = createOutbox();
    outbox.append([entry(1)]);
    const batch = outbox.nextBatch();
    outbox.append(Array.from({ length: 400 }, (_, index) => entry(index + 2)));
    assert.equal(outbox.size(), 300);
    assert.deepEqual(outbox.nextBatch(), batch);
  });
});
