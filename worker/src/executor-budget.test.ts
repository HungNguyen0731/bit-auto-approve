import { afterEach, beforeEach, describe, it, mock } from 'node:test';
import assert from 'node:assert/strict';
import { BitbucketCloudClient } from '@bitbucket-pr-approver/backend/runtime';
import type { ExecutionLease } from '@bitbucket-pr-approver/shared';
import { WorkerExecutor } from './executor.js';

const DEFERRED = /Hoãn sang lượt sau/;
const pr = (id: number, approved = false, targetBranch = 'main', workspace = 'w') => ({
  id, title: 't', state: 'OPEN', author: { username: 'dev' },
  repository: { projectOrWorkspace: workspace, slug: 'r' },
  sourceBranch: { name: 'f', commitHash: String(id).padStart(12, 'a') }, targetBranch: { name: targetBranch },
  reviewers: approved ? [{ isApproved: true, user: { username: 'me' } }] : [],
});
const lease = (autoMerge = false, repositories = ['w/*']) => ({
  executionId: 'e', jobId: 'j', workerId: 'wk', lastSequence: 0,
  bitbucketConfig: { serverType: 'cloud', baseUrl: 'x' },
  job: { dryRun: false, autoMergeOnSuccessfulBuild: autoMerge,
    rules: { repositories, authorWhitelist: ['*'], targetBranches: ['*'], mergeTargetBranches: ['main'] } },
}) as unknown as ExecutionLease;

describe('WorkerExecutor time budget', () => {
  let open: Record<string, any[]>;
  let calls: string[];
  let deployment: (id: number) => string;
  let pipeline: string | undefined;
  let ci: string;
  let userReads: number;
  let scans: number;

  beforeEach(() => {
    calls = [];
    ci = 'SUCCESSFUL';
    userReads = 0;
    scans = 0;
    pipeline = 'Pipeline - pullrequests: f';
    deployment = () => 'SUCCESSFUL';
    const client = BitbucketCloudClient.prototype;
    const stub = (name: string, fn: (...args: any[]) => Promise<any>) => mock.method(client as any, name, fn);
    stub('getCurrentUser', async () => { userReads++; return { username: 'me', workspaces: [] }; });
    stub('listWorkspaceOpenPullRequests', async (workspace) => {
      if (!open[workspace]) throw Object.assign(new Error('no access'), { code: 'WORKSPACE_NOT_FOUND' });
      return open[workspace];
    });
    stub('getCommitChecks', async () => ({ ci, pipeline }));
    stub('checkDeployment', async (_repo, commit) => { scans++; return deployment(Number(commit.replaceAll('a', ''))); });
    stub('approvePullRequest', async (_repo, id) => { calls.push(`approve ${id}`); });
    stub('mergePullRequest', async (_repo, id) => { calls.push(`merge ${id}`); });
    stub('getPullRequest', async (_repo, id) => pr(id, true));
  });
  afterEach(() => mock.restoreAll());

  it('always finishes one pull request and starts the next run with those left over', async () => {
    const executor = new WorkerExecutor();
    open = { w: [pr(1), pr(2), pr(3)] };
    const run = () => executor.execute(lease(), 't', undefined, 0);
    const first = await run();
    assert.deepEqual(calls, ['approve 1']);
    assert.equal(first.summary.status, 'COMPLETED');
    assert.equal(first.summary.failed, 0);
    assert.equal(first.summary.skipped, 2);
    assert.equal(first.logs.filter((log) => DEFERRED.test(log.failureReason || '')).length, 2);
    // PR 1 stays unapproved here on purpose: it must not push the others back.
    await run();
    await run();
    assert.deepEqual(calls, ['approve 1', 'approve 2', 'approve 3']);
  });

  it('approves new pull requests before those that only wait for a merge', async () => {
    open = { w: [pr(1, true), pr(2, false, 'qc'), pr(3, true)] };
    const result = await new WorkerExecutor().execute(lease(true), 't');
    assert.deepEqual(calls, ['approve 2', 'merge 1', 'merge 3']);
    assert.equal(result.summary.merged, 2);
  });

  it('defers an unfinished deployment scan behind pull requests that were not started', async () => {
    const executor = new WorkerExecutor();
    pipeline = undefined;
    deployment = (id) => id === 1 ? 'INCOMPLETE' : 'SUCCESSFUL';
    open = { w: [pr(1), pr(2)] };
    const first = await executor.execute(lease(), 't', undefined, 0);
    assert.deepEqual(calls, []);
    assert.equal(first.summary.failed, 0);
    assert.ok(first.logs.filter((log) => log.status === 'SKIPPED').every((log) => DEFERRED.test(log.failureReason!)));
    await executor.execute(lease(), 't', undefined, 0);
    assert.deepEqual(calls, ['approve 2']);
  });

  it('never merges or approves on an incomplete or missing deployment', async () => {
    open = { w: [pr(1, true)] };
    for (const outcome of ['INCOMPLETE', 'NOT_FOUND']) {
      deployment = () => outcome;
      await new WorkerExecutor().execute(lease(true), 't');
      pipeline = undefined;
      open = { w: [pr(1)] };
      await new WorkerExecutor().execute(lease(true), 't');
    }
    assert.deepEqual(calls, []);
  });

  it('reads the account once while runs with the same login find pull requests', async () => {
    const executor = new WorkerExecutor();
    open = { w: [pr(1, true)] };
    await executor.execute(lease(), 't');
    await executor.execute(lease(), 't');
    assert.equal(userReads, 1);
    await executor.execute(lease(), 'other login');
    assert.equal(userReads, 2);
    open = { w: [] };
    await executor.execute(lease(), 't');
    await executor.execute(lease(), 't');
    assert.equal(userReads, 3);
    open = {};
    await assert.rejects(executor.execute(lease(), 't'));
    await assert.rejects(executor.execute(lease(), 't'));
    assert.equal(userReads, 5);
  });

  it('does not look for a deployment when CI already prevents the only step left', async () => {
    pipeline = undefined;
    open = { w: [pr(1, true)] };
    for (const state of ['PENDING', 'FAILED', 'STOPPED']) {
      ci = state;
      const { logs, summary } = await new WorkerExecutor().execute(lease(true), 't');
      assert.equal(summary.alreadyApproved, 1);
      assert.match(logs.at(-1)!.failureReason!, /^Merge deferred: /);
    }
    assert.equal(scans, 0);
    assert.deepEqual(calls, []);
    // An unapproved pull request still needs that evidence.
    open = { w: [pr(1)] };
    deployment = () => 'NOT_FOUND';
    await new WorkerExecutor().execute(lease(true), 't');
    assert.equal(scans, 1);
    assert.deepEqual(calls, []);
  });

  it('still handles listed workspaces before reporting one that cannot be listed', async () => {
    open = { w: [pr(1)] };
    await assert.rejects(new WorkerExecutor().execute(lease(false, ['w/*', 'gone/*']), 't'), /no access/);
    assert.deepEqual(calls, ['approve 1']);
  });
});
