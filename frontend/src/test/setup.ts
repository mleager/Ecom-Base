import { cleanup, configure } from '@testing-library/react';
import { afterEach, beforeEach, vi } from 'vitest';

// findBy* and waitFor give up after 1 s by default. A busy CI runner can take
// longer than that to settle a render; 5 s only waits longer, it never passes a
// check that would otherwise fail.
configure({ asyncUtilTimeout: 5000 });

beforeEach(() => {
  if (typeof window === 'undefined') return;
  vi.spyOn(window, 'scrollTo').mockImplementation(() => {});
  const tails = new Map<string, Promise<unknown>>();
  Object.defineProperty(navigator, 'locks', { configurable: true, value: {
    request<T>(name: string, { signal }: { signal: AbortSignal }, action: () => Promise<T>) {
      const previous = tails.get(name) ?? Promise.resolve();
      const work = previous.catch(() => {}).then(() => {
        signal.throwIfAborted();
        return action();
      });
      tails.set(name, work);
      void work.finally(() => { if (tails.get(name) === work) tails.delete(name); }).catch(() => {});
      return work;
    },
  } });
});

afterEach(() => {
  cleanup();
});
