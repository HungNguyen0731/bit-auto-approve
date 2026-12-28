import fs from 'node:fs';
import path from 'node:path';

export interface VersionedDocument<T> {
  schemaVersion: number;
  data: T;
}

export class VersionedJsonStore<T> {
  // Every request reads these files, so parse them again only when they change on disk.
  private cache?: { stamp: string; data: T };

  constructor(
    private readonly filePath: string,
    private readonly currentVersion: number,
    private readonly initialValue: () => T,
    private readonly migrate: (
      document: VersionedDocument<unknown>
    ) => VersionedDocument<T> = (document) => document as VersionedDocument<T>
  ) {}

  read(): T {
    const stamp = this.stamp();
    if (!stamp) {
      this.cache = undefined;
      return this.initialValue();
    }
    if (this.cache?.stamp === stamp) return this.cache.data;

    const raw = fs.readFileSync(this.filePath, 'utf8');
    const parsed = JSON.parse(raw) as VersionedDocument<unknown>;
    const document =
      parsed.schemaVersion === this.currentVersion ? (parsed as VersionedDocument<T>) : this.migrate(parsed);

    if (document.schemaVersion !== this.currentVersion) {
      throw new Error(
        `Unsupported schema version ${document.schemaVersion} for ${path.basename(this.filePath)}`
      );
    }

    this.cache = { stamp, data: document.data };
    return document.data;
  }

  private stamp(): string | undefined {
    const stat = fs.statSync(this.filePath, { throwIfNoEntry: false });
    return stat && `${stat.ino}:${stat.size}:${stat.mtimeMs}`;
  }

  /**
   * Keeps a change in memory only. It reaches the disk with the next write and is
   * lost on restart, so use it only for values that are reported again anyway.
   */
  remember(data: T): void {
    const stamp = this.stamp();
    if (!stamp) return this.write(data);
    this.cache = { stamp, data };
  }

  write(data: T): void {
    // Callers may have mutated the cached value; a failed write must not keep it.
    this.cache = undefined;
    const directory = path.dirname(this.filePath);
    fs.mkdirSync(directory, { recursive: true, mode: 0o700 });

    const document: VersionedDocument<T> = {
      schemaVersion: this.currentVersion,
      data,
    };
    const tempPath = `${this.filePath}.tmp.${process.pid}.${Date.now()}`;
    const descriptor = fs.openSync(tempPath, 'w', 0o600);

    try {
      fs.writeFileSync(descriptor, JSON.stringify(document), 'utf8');
      fs.fsyncSync(descriptor);
    } finally {
      fs.closeSync(descriptor);
    }

    fs.renameSync(tempPath, this.filePath);
    const stamp = this.stamp();
    if (stamp) this.cache = { stamp, data };
  }

  update(mutator: (data: T) => T): T {
    const next = mutator(this.read());
    this.write(next);
    return next;
  }
}
