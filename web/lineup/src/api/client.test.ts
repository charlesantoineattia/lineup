import { describe, expect, it, vi } from 'vitest';
import { fixtures } from '../test/fixtures';
import { HubClient, type HubClientOptions } from './client';
import { HubError } from './errors';

type Call = { url: string; init: RequestInit; headers: Headers };

function json(body: unknown, status = 200, headers: Record<string, string> = {}): Response {
  return new Response(body === undefined ? null : JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', ...headers },
  });
}

function setup(responses: Array<Response | Error>, options: Partial<HubClientOptions> = {}) {
  const calls: Call[] = [];
  const queue = [...responses];
  const fetch = vi.fn(async (url: string | URL | Request, init?: RequestInit) => {
    calls.push({ url: String(url), init: init ?? {}, headers: new Headers(init?.headers) });
    const next = queue.shift();
    if (!next) throw new Error('No response left');
    if (next instanceof Error) throw next;
    return next;
  });
  const onUnauthorized = vi.fn();
  let keys = 0;
  const client = new HubClient({
    getToken: () => 'hub_token',
    onUnauthorized,
    fetch: fetch as unknown as typeof globalThis.fetch,
    newKey: () => `key-${++keys}`,
    ...options,
  });
  return { client, calls, onUnauthorized };
}

describe('HubClient', () => {
  it('sends the bearer token and reads the JSON', async () => {
    const { client, calls } = setup([json({ device: fixtures.devicePair.device })]);
    const answer = await client.request<{ device: { id: string } }>('/devices/me');
    expect(answer.device.id).toBe('d_162d8f3f');
    expect(calls[0]!.url).toBe('/hub/v1/devices/me');
    expect(calls[0]!.headers.get('Authorization')).toBe('Bearer hub_token');
    expect(calls[0]!.init.credentials).toBe('omit');
  });

  it('builds the query string and leaves out empty values', async () => {
    const { client, calls } = setup([json({})]);
    await client.request('/overview', { query: { space: 'pro', cursor: undefined, limit: null } });
    expect(calls[0]!.url).toBe('/hub/v1/overview?space=pro');
  });

  it('sends an Idempotency-Key on writes, never on reads', async () => {
    const { client, calls } = setup([json({}), json({}, 201), json({}, 201)]);
    await client.request('/reminders');
    await client.request('/reminders', { method: 'POST', body: { title: 'x' } });
    await client.request('/reminders', { method: 'POST', body: { title: 'x' }, idempotencyKey: 'retry-1' });
    expect(calls[0]!.headers.has('Idempotency-Key')).toBe(false);
    expect(calls[1]!.headers.get('Idempotency-Key')).toBe('key-1');
    expect(calls[1]!.headers.get('Content-Type')).toBe('application/json');
    expect(calls[1]!.init.body).toBe('{"title":"x"}');
    expect(calls[2]!.headers.get('Idempotency-Key')).toBe('retry-1');
  });

  it('keeps the same key across retries of one call', async () => {
    const { client, calls } = setup([new TypeError('Failed to fetch'), json({}, 201)]);
    const key = 'one-logical-write';
    await expect(client.request('/meals', { method: 'POST', body: {}, idempotencyKey: key })).rejects.toThrow();
    await client.request('/meals', { method: 'POST', body: {}, idempotencyKey: key });
    expect(calls.map((call) => call.headers.get('Idempotency-Key'))).toEqual([key, key]);
  });

  it('can send no key at all', async () => {
    const { client, calls } = setup([json({}, 202)]);
    await client.request('/refresh', { method: 'POST', idempotencyKey: false });
    expect(calls[0]!.headers.has('Idempotency-Key')).toBe(false);
  });

  it('quotes the rev in If-Match', async () => {
    const { client, calls } = setup([json({})]);
    await client.request('/reminders/x', { method: 'PUT', body: {}, ifMatch: 'abc123' });
    expect(calls[0]!.headers.get('If-Match')).toBe('"abc123"');
  });

  it('answers a 304 from the copy kept with its ETag', async () => {
    const { client, calls } = setup([
      json(fixtures.overview, 200, { ETag: 'W/"v1"' }),
      new Response(null, { status: 304 }),
    ]);
    const first = await client.send('/overview');
    const second = await client.send('/overview');
    expect(calls[0]!.headers.has('If-None-Match')).toBe(false);
    expect(calls[1]!.headers.get('If-None-Match')).toBe('W/"v1"');
    expect(first.fromCache).toBe(false);
    expect(second.status).toBe(304);
    expect(second.fromCache).toBe(true);
    expect(second.data).toEqual(fixtures.overview);
  });

  it('forgets the kept copies on sign-out', async () => {
    const { client, calls } = setup([json({}, 200, { ETag: 'W/"v1"' }), json({}, 200)]);
    await client.request('/overview');
    client.forget();
    await client.request('/overview');
    expect(calls[1]!.headers.has('If-None-Match')).toBe(false);
  });

  it('maps the error envelope to a HubError', async () => {
    const { client } = setup([json({ detail: 'Title is required.', code: 'invalid', field: 'title' }, 422)]);
    const error = await client.request('/reminders', { method: 'POST', body: {} }).catch((e: unknown) => e);
    expect(error).toBeInstanceOf(HubError);
    expect(error).toMatchObject({ code: 'invalid', status: 422, field: 'title', detail: 'Title is required.' });
  });

  it('reads Retry-After on a 429', async () => {
    const { client } = setup([json({ detail: 'Too many.', code: 'rate_limited' }, 429, { 'Retry-After': '42' })]);
    const error = (await client.request('/devices/pair', { method: 'POST', auth: false }).catch((e: unknown) => e)) as HubError;
    expect(error.code).toBe('rate_limited');
    expect(error.retryAfter).toBe(42);
  });

  it('carries the current item of a 412', async () => {
    const current = { id: 'r1', rev: 'new' };
    const { client } = setup([json({ detail: 'Changed.', code: 'changed_elsewhere', current }, 412)]);
    const error = (await client.request('/reminders/r1', { method: 'PUT', body: {}, ifMatch: 'old' }).catch((e: unknown) => e)) as HubError;
    expect(error.code).toBe('changed_elsewhere');
    expect(error.current()).toEqual(current);
  });

  it('maps a body that is not the envelope by its status', async () => {
    const { client } = setup([new Response('<html>Bad gateway</html>', { status: 502 })]);
    const error = (await client.request('/dev').catch((e: unknown) => e)) as HubError;
    expect(error.code).toBe('upstream');
    expect(error.detail).toBe('HTTP 502');
  });

  it('turns a network failure into offline', async () => {
    const { client } = setup([new TypeError('Failed to fetch')]);
    const error = (await client.request('/overview').catch((e: unknown) => e)) as HubError;
    expect(error.code).toBe('offline');
    expect(error.status).toBe(0);
  });

  it('turns a slow answer into timeout', async () => {
    const fetch = vi.fn(
      (_url: string, init?: RequestInit) =>
        new Promise<Response>((_resolve, reject) => {
          init?.signal?.addEventListener('abort', () => reject(new DOMException('Aborted', 'AbortError')));
        }),
    );
    const client = new HubClient({ getToken: () => 't', fetch: fetch as unknown as typeof globalThis.fetch });
    const error = (await client.request('/overview', { timeoutMs: 5 }).catch((e: unknown) => e)) as HubError;
    expect(error.code).toBe('timeout');
  });

  it('reports a 401 so the app goes back to pairing', async () => {
    const { client, onUnauthorized } = setup([json(fixtures.errorUnauthorized, 401)]);
    const error = (await client.request('/overview').catch((e: unknown) => e)) as HubError;
    expect(error.code).toBe('unauthorized');
    expect(onUnauthorized).toHaveBeenCalledTimes(1);
    expect(onUnauthorized).toHaveBeenCalledWith(error);
  });

  it('does not report a 401 of a call made without the token', async () => {
    const { client, onUnauthorized } = setup([json(fixtures.errorUnauthorized, 401)]);
    await client.request('/devices/pair', { method: 'POST', auth: false }).catch(() => undefined);
    expect(onUnauthorized).not.toHaveBeenCalled();
  });

  it('refuses an authenticated call without a token, sending nothing', async () => {
    const { client, calls } = setup([], { getToken: () => null });
    const error = (await client.request('/overview').catch((e: unknown) => e)) as HubError;
    expect(error.code).toBe('unauthorized');
    expect(calls).toHaveLength(0);
  });

  it('pairs without a token', async () => {
    const { client, calls } = setup([json(fixtures.devicePair, 201)], { getToken: () => null });
    const answer = await client.request('/devices/pair', { method: 'POST', auth: false, body: { code: 'X' } });
    expect(answer).toEqual(fixtures.devicePair);
    expect(calls[0]!.headers.has('Authorization')).toBe(false);
  });

  it('says when the service worker answered from its offline copy', async () => {
    const { client } = setup([json({ a: 1 }, 200, { 'X-Lineup-Offline': '1' })]);
    const answer = await client.send('/overview');
    expect(answer.offline).toBe(true);
    expect(answer.data).toEqual({ a: 1 });
  });

  it('returns nothing for a 204', async () => {
    const { client } = setup([new Response(null, { status: 204 })]);
    await expect(client.request('/devices/d_1', { method: 'DELETE' })).resolves.toBeUndefined();
  });
});
