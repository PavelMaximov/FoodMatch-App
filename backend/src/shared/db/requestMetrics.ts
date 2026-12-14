import { AsyncLocalStorage } from 'async_hooks';

export type RequestMetrics = { queries: number; databaseMs: number; authMs: number };
export const requestMetrics = new AsyncLocalStorage<RequestMetrics>();

// Measure stages, never SQL parameters, tokens or recipe contents.
export async function measureDatabase<T>(task: () => Promise<T>): Promise<T> {
  const metrics = requestMetrics.getStore();
  if (!metrics) return task();
  const started = performance.now();
  metrics.queries++;
  try { return await task(); }
  finally { metrics.databaseMs += performance.now() - started; }
}
