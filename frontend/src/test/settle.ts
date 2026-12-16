import { act } from '@testing-library/react';

// settle lets React finish the work a load or save left pending (passive
// effects such as focus moves, and queued re-renders) before a test acts or
// asserts. A findBy* query resolves as soon as the element exists, which on a
// busy machine can be before that work runs, so a change event fired then is
// lost or focus has not moved yet.
export async function settle(): Promise<void> {
  await act(async () => { await new Promise((done) => setTimeout(done, 0)); });
}
