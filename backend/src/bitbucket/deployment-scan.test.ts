import { afterEach, beforeEach, describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { MockAgent, getGlobalDispatcher, setGlobalDispatcher, type Dispatcher } from 'undici';
import { BitbucketCloudClient, type DeploymentScan } from './cloud-client.js';

const repo = { projectOrWorkspace: 'ws', slug: 'repo' };
const hash = (value: string) => value.repeat(12).slice(0, 12).padEnd(40, '0');
const short = (value: string) => hash(value).slice(0, 12);

describe('checkDeployment', () => {
  let original: Dispatcher;
  let agent: MockAgent;
  let requested: number[];
  let pages: Array<string[] | number>;
  const client = () => new BitbucketCloudClient({ serverType: 'cloud', baseUrl: '', authType: 'bearer', token: 't' } as any);

  beforeEach(() => {
    original = getGlobalDispatcher();
    agent = new MockAgent();
    agent.disableNetConnect();
    setGlobalDispatcher(agent);
    requested = [];
    agent.get('https://api.bitbucket.org').intercept({ path: /deployments/ }).reply((options) => {
      const number = Number(new URL(options.path, 'https://x').searchParams.get('page') || 1);
      requested.push(number);
      const page = pages[number - 1];
      if (typeof page === 'number') return { statusCode: page, data: '' };
      return {
        statusCode: 200,
        responseOptions: { headers: { 'content-type': 'application/json' } },
        data: {
          values: page.map((value) => ({
            release: { commit: { hash: hash(value) } }, state: { name: 'COMPLETED', status: { name: 'SUCCESSFUL' } },
          })),
          next: number < pages.length
            ? `https://api.bitbucket.org/2.0/repositories/ws/repo/deployments?pagelen=100&page=${number + 1}` : undefined,
        },
      };
    }).persist();
  });
  afterEach(() => setGlobalDispatcher(original));

  it('resumes at the next page and reports not found only after a whole scan', async () => {
    pages = [['a'], ['b'], ['c'], ['d']];
    const scans = new Map<string, DeploymentScan>();
    assert.equal(await client().checkDeployment(repo, short('d'), scans, 0), 'INCOMPLETE');
    assert.equal(await client().checkDeployment(repo, short('d'), scans, 0), 'INCOMPLETE');
    assert.deepEqual(requested, [1, 2]);
    const third = client();
    assert.equal(await third.checkDeployment(repo, short('e'), scans), 'NOT_FOUND');
    assert.deepEqual(requested, [1, 2, 3, 4, 1, 2]);
    assert.equal(await third.checkDeployment(repo, short('f'), scans), 'NOT_FOUND');
    assert.equal(await third.checkDeployment(repo, short('d'), scans), 'SUCCESSFUL');
    assert.equal(requested.length, 6);
  });

  it('reads at most ten pages per scan and finds a later deployment on the next run', async () => {
    pages = Array.from({ length: 15 }, () => ['a']);
    const scans = new Map<string, DeploymentScan>();
    assert.equal(await client().checkDeployment(repo, short('b'), scans), 'NOT_FOUND');
    assert.deepEqual(requested, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
    pages[0] = ['b'];
    assert.equal(await client().checkDeployment(repo, short('b'), scans), 'SUCCESSFUL');
    assert.equal(requested.at(-1), 1);
  });

  it('repeats a fruitless scan only when the statuses change or five minutes pass', async (t) => {
    t.mock.timers.enable({ apis: ['Date'], now: 1_000_000 });
    pages = [['a'], ['b']];
    const scans = new Map<string, DeploymentScan>();
    const check = (value: string, version?: string) => client().checkDeployment(repo, short(value), scans, Infinity, version);
    assert.equal(await check('c', 'v1'), 'NOT_FOUND');
    assert.equal(await check('c', 'v1'), 'NOT_FOUND');
    assert.equal(requested.length, 2);
    assert.equal(await check('c', 'v2'), 'NOT_FOUND');
    assert.equal(requested.length, 4);
    t.mock.timers.tick(5 * 60_000);
    assert.equal(await check('c', 'v2'), 'NOT_FOUND');
    assert.equal(requested.length, 6);
    // A success seen while scanning for another commit counts at once.
    pages[1] = ['c'];
    assert.equal(await check('d', 'v1'), 'NOT_FOUND');
    assert.equal(await check('c', 'v2'), 'SUCCESSFUL');
    assert.equal(requested.length, 8);
    // Without a version nothing is remembered.
    await check('e');
    await check('e');
    assert.equal(requested.length, 12);
  });

  it('starts over after a kept page link stops working, but not after a rate limit', async () => {
    pages = [['a'], 429, ['c']];
    const scans = new Map<string, DeploymentScan>();
    await assert.rejects(client().checkDeployment(repo, short('c'), scans), /rate limit/);
    pages[1] = 404;
    await assert.rejects(client().checkDeployment(repo, short('c'), scans), /not found/i);
    pages[1] = ['b'];
    assert.equal(await client().checkDeployment(repo, short('c'), scans), 'SUCCESSFUL');
    assert.deepEqual(requested, [1, 2, 2, 1, 2, 3]);
  });
});
