import { createHash, randomUUID } from "node:crypto";

import type { AgentProviderId } from "./types.js";

export interface ConversationRecord {
  id: string;
  provider: AgentProviderId;
  model: string;
  baseURL: string;
  apiKeyFingerprint: string;
  data: unknown;
  updatedAt: number;
  expiresAt: number;
}

export interface ConversationStoreOptions {
  ttlMs?: number;
  maxEntries?: number;
  now?: () => number;
  generateId?: () => string;
}

export class InMemoryConversationStore {
  private readonly records = new Map<string, ConversationRecord>();
  private readonly ttlMs: number;
  private readonly maxEntries: number;
  private readonly now: () => number;
  private readonly generateId: () => string;

  constructor(options: ConversationStoreOptions = {}) {
    this.ttlMs = options.ttlMs ?? 20 * 60 * 1000;
    this.maxEntries = options.maxEntries ?? 8;
    this.now = options.now ?? Date.now;
    this.generateId =
      options.generateId ??
      (() => `conv_${randomUUID().replaceAll("-", "")}`);
  }

  get(id: string): ConversationRecord | undefined {
    this.pruneExpired();
    return this.records.get(id);
  }

  save(input: {
    id?: string;
    provider: AgentProviderId;
    model: string;
    baseURL: string;
    apiKey: string;
    data: unknown;
  }): ConversationRecord {
    this.pruneExpired();
    const id =
      input.id && this.records.has(input.id) ? input.id : this.generateId();
    const timestamp = this.now();
    const record: ConversationRecord = {
      id,
      provider: input.provider,
      model: input.model,
      baseURL: input.baseURL,
      apiKeyFingerprint: fingerprintAPIKey(input.apiKey),
      data: input.data,
      updatedAt: timestamp,
      expiresAt: timestamp + this.ttlMs
    };
    this.records.set(id, record);
    this.enforceLimit();
    return record;
  }

  delete(id: string): void {
    this.records.delete(id);
  }

  get size(): number {
    this.pruneExpired();
    return this.records.size;
  }

  private pruneExpired(): void {
    const timestamp = this.now();
    for (const [id, record] of this.records) {
      if (record.expiresAt <= timestamp) {
        this.records.delete(id);
      }
    }
  }

  private enforceLimit(): void {
    if (this.records.size <= this.maxEntries) {
      return;
    }
    const ordered = [...this.records.values()].sort(
      (lhs, rhs) => lhs.updatedAt - rhs.updatedAt
    );
    const excess = this.records.size - this.maxEntries;
    for (const record of ordered.slice(0, excess)) {
      this.records.delete(record.id);
    }
  }
}

export function fingerprintAPIKey(apiKey: string): string {
  return createHash("sha256").update(apiKey, "utf8").digest("hex").slice(0, 24);
}
