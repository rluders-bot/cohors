import assert from 'node:assert/strict';
import { afterEach, test } from 'node:test';
import { loadReleases } from './changelog.ts';

const realFetch = globalThis.fetch;
afterEach(() => {
  globalThis.fetch = realFetch;
});

function stubFetch(response: () => Response): { headers: Headers[] } {
  const calls = { headers: [] as Headers[] };
  globalThis.fetch = (async (_input: RequestInfo | URL, init?: RequestInit) => {
    calls.headers.push(new Headers(init?.headers));
    return response();
  }) as typeof fetch;
  return calls;
}

const rateLimited = () =>
  new Response('{"message":"API rate limit exceeded for 203.0.113.7."}', { status: 403 });

test('authenticates the request with GITHUB_TOKEN', async () => {
  const calls = stubFetch(() => Response.json([]));
  await loadReleases({ GITHUB_TOKEN: 'ci-token' });
  assert.equal(calls.headers[0]?.get('authorization'), 'Bearer ci-token');
});

test('sends no authorization header without a token', async () => {
  const calls = stubFetch(() => Response.json([]));
  await loadReleases({});
  assert.equal(calls.headers[0]?.has('authorization'), false);
});

test('returns the published releases', async () => {
  stubFetch(() =>
    Response.json([
      { tag_name: 'v0.1.0', name: 'v0.1.0', draft: false, prerelease: false, published_at: '2026-12-01T00:00:00Z', html_url: 'https://example.test/v0.1.0', body: 'First release' },
      { tag_name: 'v0.2.0', name: 'v0.2.0', draft: true, prerelease: false, published_at: null, created_at: '2026-12-10T00:00:00Z', html_url: 'https://example.test/v0.2.0', body: '' },
    ]),
  );
  const entries = await loadReleases({ GITHUB_TOKEN: 'ci-token' });
  assert.deepEqual(entries.map((entry) => entry.id), ['v0.1.0']);
});

test('leaves out the rolling development build', async () => {
  stubFetch(() =>
    Response.json([
      { tag_name: 'dev', name: 'Cohors development build', draft: false, prerelease: true, published_at: '2026-12-20T00:00:00Z', html_url: 'https://example.test/dev', body: 'Development build' },
      { tag_name: 'v0.1.0', name: 'v0.1.0', draft: false, prerelease: false, published_at: '2026-12-01T00:00:00Z', html_url: 'https://example.test/v0.1.0', body: 'First release' },
    ]),
  );
  const entries = await loadReleases({ GITHUB_TOKEN: 'ci-token' });
  assert.deepEqual(entries.map((entry) => entry.id), ['v0.1.0']);
});

test('a rate-limited request fails instead of returning no releases', async () => {
  stubFetch(rateLimited);
  await assert.rejects(loadReleases({ GITHUB_TOKEN: 'ci-token' }), (error: Error) => {
    assert.match(error.message, /API rate limit exceeded/);
    assert.doesNotMatch(error.message, /set GITHUB_TOKEN/);
    return true;
  });
});

test('a rate-limited request without a token says how to authenticate', async () => {
  stubFetch(rateLimited);
  await assert.rejects(loadReleases({}), /API rate limit exceeded[\s\S]*set GITHUB_TOKEN/);
});
