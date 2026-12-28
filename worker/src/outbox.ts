import fs from 'node:fs';
import path from 'node:path';
import type { LogBatchRequest, LogBatchResponse, WorkerLogEntry } from '@bitbucket-pr-approver/shared';

interface OutboxData {
  entries: WorkerLogEntry[];
  lastSequences: Record<string, number>;
  /** Last batch number the control plane accepted, per execution, oldest first. */
  acceptedBatches: Record<string, number>;
  /** Batch that may have reached the control plane; resend exactly this one. */
  inFlight?: { executionId: string; sequence: number; ids: string[] };
}

const MAX_ENTRIES = 300;
const MAX_BATCH = 50;
const MAX_ACCEPTED_BATCHES = 20;
// Wait for the control plane well before MAX_ENTRIES would drop unsent logs.
export const OUTBOX_BACKPRESSURE = 200;

export class WorkerOutbox {
  constructor(private readonly filePath: string) {}

  append(entries: WorkerLogEntry[]): number {
    const current = this.read();
    const deduplicated = new Map(current.entries.map((entry) => [entry.id, entry]));
    for (const entry of entries) deduplicated.set(entry.id, entry);
    const sorted = [...deduplicated.values()].sort((left, right) => left.sequence - right.sequence);
    const sending = new Set(current.inFlight?.ids);
    let excess = sorted.length - MAX_ENTRIES;
    const retained = sorted.filter((entry) => sending.has(entry.id) || excess-- <= 0);
    const lastSequences = { ...current.lastSequences };
    for (const entry of entries) {
      lastSequences[entry.executionId] = Math.max(
        lastSequences[entry.executionId] || 0,
        entry.sequence
      );
    }
    this.write({ ...current, entries: retained, lastSequences });
    return retained.length;
  }

  /**
   * Next batch to send, recorded on disk first. The control plane accepts up to
   * MAX_BATCH entries under one `sequence` and ignores a `sequence` it has seen,
   * so a batch whose response was lost must be resent without extra entries.
   */
  nextBatch(): { executionId: string; sequence: number; items: WorkerLogEntry[] } | undefined {
    const data = this.read();
    if (data.inFlight) {
      const { executionId, sequence, ids } = data.inFlight;
      const sending = new Set(ids);
      const items = data.entries.filter((entry) => sending.has(entry.id));
      if (items.length > 0) return { executionId, sequence, items };
    }
    const first = data.entries[0];
    if (!first) return undefined;
    const { executionId } = first;
    const accepted = data.acceptedBatches[executionId];
    // System streams outlive executions, so keep one entry per batch there: the
    // entry's own sequence stays valid even if an older Worker version takes over.
    // An execution without a known batch number may come from such a version, whose
    // first entry may already have been accepted; send that entry alone.
    const single = executionId.startsWith('system-') || accepted === undefined;
    const items = single
      ? [first]
      : data.entries.filter((entry) => entry.executionId === executionId).slice(0, MAX_BATCH);
    const sequence = single ? first.sequence : accepted + 1;
    this.write({ ...data, inFlight: { executionId, sequence, ids: items.map((entry) => entry.id) } });
    return { executionId, sequence, items };
  }

  acknowledge(acceptedThrough: number): number {
    const data = this.read();
    if (!data.inFlight) return data.entries.length;
    const { executionId, sequence, ids } = data.inFlight;
    const system = executionId.startsWith('system-');
    if (acceptedThrough < sequence) throw new Error('Control plane did not accept the log batch');
    // A higher number means this one was used before, so the entries may have been
    // ignored. Keep them for the next number; the control plane removes duplicates.
    const stored = system || acceptedThrough === sequence;
    const sent = new Set(stored ? ids : []);
    const entries = data.entries.filter((entry) => !sent.has(entry.id));
    // Execution sequences come from the lease; only long-lived system streams
    // continue from this map. Drop finished executions so the file stays small.
    const pending = new Set(entries.map((entry) => entry.executionId));
    const lastSequences = Object.fromEntries(Object.entries(data.lastSequences)
      .filter(([id]) => id.startsWith('system-') || pending.has(id)));
    let acceptedBatches = data.acceptedBatches;
    if (!system) {
      // The running execution is often fully sent between two entries, so keep
      // recent numbers as well as those with entries still waiting.
      const { [executionId]: _previous, ...rest } = acceptedBatches;
      const updated = Object.entries({ ...rest, [executionId]: acceptedThrough });
      acceptedBatches = Object.fromEntries(updated.filter(([id], index) =>
        pending.has(id) || index >= updated.length - MAX_ACCEPTED_BATCHES));
    }
    this.write({ entries, lastSequences, acceptedBatches });
    return entries.length;
  }

  nextSequence(executionId: string): number {
    return (this.read().lastSequences[executionId] || 0) + 1;
  }

  size(): number {
    return this.read().entries.length;
  }

  private read(): OutboxData {
    if (!fs.existsSync(this.filePath)) return { entries: [], lastSequences: {}, acceptedBatches: {} };
    const data = JSON.parse(fs.readFileSync(this.filePath, 'utf8')) as Partial<OutboxData>;
    return {
      entries: data.entries || [],
      lastSequences: data.lastSequences || {},
      acceptedBatches: data.acceptedBatches || {},
      inFlight: data.inFlight,
    };
  }

  private write(data: OutboxData): void {
    fs.mkdirSync(path.dirname(this.filePath), { recursive: true, mode: 0o700 });
    const temporary = `${this.filePath}.tmp.${process.pid}.${Date.now()}`;
    fs.writeFileSync(temporary, JSON.stringify(data, null, 2), { mode: 0o600 });
    fs.renameSync(temporary, this.filePath);
  }
}

/** Single-flight sender: callers during a flush join it, and it drains entries added meanwhile. */
export function createOutboxFlusher(
  outbox: WorkerOutbox,
  client: { sendLogs(executionId: string, batch: LogBatchRequest): Promise<LogBatchResponse> }
): () => Promise<void> {
  let active: Promise<void> | undefined;
  const drain = async () => {
    for (let batch = outbox.nextBatch(); batch; batch = outbox.nextBatch()) {
      const { executionId, sequence, items } = batch;
      const accepted = await client.sendLogs(executionId, { sequence, items });
      outbox.acknowledge(accepted.acceptedThrough);
    }
  };
  return () => {
    active ??= drain().finally(() => { active = undefined; });
    return active;
  };
}
