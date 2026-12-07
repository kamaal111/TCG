import { CARD_IMAGE_ORIGIN_ERROR_REASONS, HttpCardImageOriginClient } from '../origin-client.ts';

describe('HttpCardImageOriginClient', () => {
  test('accepts allowlisted image bytes', async () => {
    const client = new HttpCardImageOriginClient({
      fetch: () => Promise.resolve(new Response(new Uint8Array([1, 2]), { headers: { 'Content-Type': 'image/png' } })),
    });

    expect(await client.fetchImage('https://images.scrydex.com/image')).toMatchObject({
      value: { body: new Uint8Array([1, 2]), contentType: 'image/png' },
    });
  });

  test('rejects unsupported content and oversized bodies', async () => {
    const unsupported = new HttpCardImageOriginClient({
      fetch: () => Promise.resolve(new Response('html', { headers: { 'Content-Type': 'text/html' } })),
    });

    const oversized = new HttpCardImageOriginClient({
      maxBytes: 1,
      fetch: () => Promise.resolve(new Response(new Uint8Array([1, 2]), { headers: { 'Content-Type': 'image/png' } })),
    });

    expect(await unsupported.fetchImage('https://images.scrydex.com/image')).toMatchObject({
      error: { reason: CARD_IMAGE_ORIGIN_ERROR_REASONS.INVALID_CONTENT_TYPE, isRetryable: false },
    });
    expect(await oversized.fetchImage('https://images.scrydex.com/image')).toMatchObject({
      error: { reason: CARD_IMAGE_ORIGIN_ERROR_REASONS.INVALID_CONTENT_LENGTH, isRetryable: false },
    });
  });

  test('does not make a network request for an unapproved origin', async () => {
    const fetch = vi.fn<typeof globalThis.fetch>(() => Promise.resolve(new Response()));
    const client = new HttpCardImageOriginClient({ fetch });

    expect((await client.fetchImage('https://images.example.com/image')).isErr()).toBe(true);
    expect(fetch).not.toHaveBeenCalled();
  });

  test('declines redirects and does not retry them', async () => {
    const url = 'https://images.scrydex.com/image';
    const redirect = Response.redirect('https://images.example.com/image');
    const fetch = vi.fn<typeof globalThis.fetch>(() => Promise.resolve(redirect));
    const client = new HttpCardImageOriginClient({ fetch });

    expect(await client.fetchImage(url)).toMatchObject({ error: { statusCode: 302, isRetryable: false } });
    expect(fetch).toHaveBeenCalledExactlyOnceWith(url, { redirect: 'manual', signal: expect.any(AbortSignal) });
  });

  test('cancels a stream once the received image exceeds the byte limit', async () => {
    const cancel = vi.fn<() => void>();

    const body = new ReadableStream<Uint8Array>({
      start(controller) {
        controller.enqueue(new Uint8Array([1, 2]));
        controller.enqueue(new Uint8Array([3, 4]));
      },
      cancel,
    });

    const client = new HttpCardImageOriginClient({
      maxBytes: 3,
      fetch: () => Promise.resolve(new Response(body, { headers: { 'Content-Type': 'image/png' } })),
    });

    expect(await client.fetchImage('https://images.scrydex.com/image')).toMatchObject({
      error: { reason: CARD_IMAGE_ORIGIN_ERROR_REASONS.INVALID_CONTENT_LENGTH, isRetryable: false },
    });
    expect(cancel).toHaveBeenCalledOnce();
  });
});
