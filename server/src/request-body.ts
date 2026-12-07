import { BYTES_PER_KB } from './constants/size.ts';

const INITIAL_BUFFER_SIZE = 64 * BYTES_PER_KB;

export async function readBoundedBody(
  body: ReadableStream<Uint8Array>,
  options: { maxBytes: number; timeoutMs: number; tooLarge: () => Error; timedOut: () => Error },
): Promise<Buffer<ArrayBuffer>> {
  const reader = body.getReader();
  let timedOut = false;

  const timer = setTimeout(() => {
    timedOut = true;
    void reader.cancel().catch(() => undefined);
  }, options.timeoutMs);

  try {
    let buffer = Buffer.allocUnsafe(Math.min(options.maxBytes, INITIAL_BUFFER_SIZE));
    let size = 0;

    while (true) {
      const chunk = await reader.read();

      if (timedOut) {
        throw options.timedOut();
      }

      if (chunk.done) {
        return buffer.subarray(0, size);
      }

      const nextSize = size + chunk.value.byteLength;

      if (nextSize > options.maxBytes) {
        throw options.tooLarge();
      }

      if (nextSize > buffer.byteLength) {
        const grown = Buffer.allocUnsafe(Math.min(options.maxBytes, Math.max(nextSize, buffer.byteLength * 2)));
        buffer.copy(grown, 0, 0, size);
        buffer = grown;
      }

      buffer.set(chunk.value, size);
      size = nextSize;
    }
  } finally {
    clearTimeout(timer);
    void reader.cancel().catch(() => undefined);
    reader.releaseLock();
  }
}
