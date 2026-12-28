import { describe, it, beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import { MockAgent, setGlobalDispatcher, getGlobalDispatcher } from 'undici';
import { WorkerExecutor } from './executor.js';
import type { ExecutionLease } from '@bitbucket-pr-approver/shared';

describe('WorkerExecutor Session Auth and CI Optimization Tests', () => {
  let mockAgent: MockAgent;
  let originalDispatcher: any;

  beforeEach(() => {
    originalDispatcher = getGlobalDispatcher();
    mockAgent = new MockAgent();
    mockAgent.disableNetConnect();
    setGlobalDispatcher(mockAgent);
  });

  afterEach(() => {
    setGlobalDispatcher(originalDispatcher);
  });

  it('correctly parses session auth token containing cookie and csrfToken JSON', () => {
    const executor = new WorkerExecutor();
    const lease: ExecutionLease = {
      executionId: 'exec-1',
      idempotencyKey: 'idemp-1',
      jobId: 'job-1',
      jobRevision: '1',
      workerId: 'worker-1',
      trigger: 'MANUAL',
      status: 'LEASED',
      scheduledFor: new Date().toISOString(),
      createdAt: new Date().toISOString(),
      lastSequence: 0,
      job: {
        id: 'job-1',
        name: 'Test Job',
        rules: {
          repositories: ['my-ws/my-repo'],
          authorWhitelist: ['test-author'],
          targetBranches: ['main'],
          mergeTargetBranches: ['main'],
          excludeSelf: true,
          ignoreDrafts: true,
          ignoreWithConflicts: true,
        },
        intervalSeconds: 60,
        dryRun: false,
        autoMergeOnSuccessfulBuild: true,
      },
      bitbucketConfig: {
        serverType: 'cloud',
        baseUrl: 'https://bitbucket.org/!api/2.0',
        authType: 'session',
      },
    };

    const sessionPayload = JSON.stringify({
      cookie: 'cloud.session.token=xyz; bb_session=abc',
      csrfToken: 'csrf-12345',
    });

    const config = (executor as any).buildBitbucketConfig(lease, sessionPayload);
    assert.equal(config.authType, 'session');
    assert.equal(config.cookie, 'cloud.session.token=xyz; bb_session=abc');
    assert.equal(config.csrfToken, 'csrf-12345');
  });

  it('preserves existing cookie and csrfToken on lease when token is raw', () => {
    const executor = new WorkerExecutor();
    const lease: ExecutionLease = {
      executionId: 'exec-2',
      idempotencyKey: 'idemp-2',
      jobId: 'job-2',
      jobRevision: '1',
      workerId: 'worker-1',
      trigger: 'MANUAL',
      status: 'LEASED',
      scheduledFor: new Date().toISOString(),
      createdAt: new Date().toISOString(),
      lastSequence: 0,
      job: {
        id: 'job-2',
        name: 'Test Job',
        rules: {
          repositories: ['my-ws/my-repo'],
          authorWhitelist: ['*'],
          targetBranches: ['*'],
          excludeSelf: true,
          ignoreDrafts: true,
          ignoreWithConflicts: true,
        },
        intervalSeconds: 60,
        dryRun: false,
      },
      bitbucketConfig: {
        serverType: 'cloud',
        baseUrl: 'https://bitbucket.org/!api/2.0',
        authType: 'session',
        cookie: 'saved-cookie',
        csrfToken: 'saved-csrf',
      },
    };

    const config = (executor as any).buildBitbucketConfig(lease, 'raw-token');
    assert.equal(config.authType, 'session');
    assert.equal(config.cookie, 'saved-cookie');
    assert.equal(config.csrfToken, 'saved-csrf');
  });

  for (const scenario of ['merge', 'siblings', 'failed deployment', 'dry run', 'pending CI', 'stopped siblings', 'pipeline only', 'already approved', 'already approved merge']) {
    it(`checks PR pipeline or deployment before approving: ${scenario}`, async () => {
      const executor = new WorkerExecutor();
      const pool = mockAgent.get('https://bitbucket.org');

      // 1. /user
      pool.intercept({ path: '/!api/2.0/user', method: 'GET' }).reply(200, {
        account_id: 'acc-123',
        nickname: 'approver-bot',
        display_name: 'Approver Bot',
      }, { headers: { 'content-type': 'application/json' } });

      // 2. /user/workspaces
      pool.intercept({ path: '/!api/2.0/user/workspaces?pagelen=100', method: 'GET' }).reply(200, {
        values: [{ workspace: { slug: 'my-ws', name: 'My WS', uuid: '{ws-1}' } }],
      }, { headers: { 'content-type': 'application/json' } });

      // 3. listWorkspaceOpenPullRequests
      pool.intercept({
        path: /^\/!api\/internal\/workspaces\/my-ws\/pullrequests/,
        method: 'GET',
      }).reply(200, {
        values: (scenario === 'siblings' ? [101, 102, 103] : [101]).map(id => ({
          id,
          title: 'Feature: optimize pacing',
          state: 'OPEN',
          author: { account_id: 'dev-1', nickname: 'dev1', display_name: 'Dev One' },
          destination: {
            repository: { full_name: 'my-ws/my-repo', slug: 'my-repo' },
            branch: { name: id === 101 ? 'main' : 'qc' },
          },
          source: {
            branch: { name: 'feature/pacing' },
            commit: { hash: id === 103 ? '111111111111' : 'abcdef123456' },
          },
          participants: scenario.startsWith('already approved')
            ? [{ user: { account_id: 'acc-123', nickname: 'approver-bot' }, approved: true }] : [],
        })),
      }, { headers: { 'content-type': 'application/json' } });

      if (scenario !== 'stopped siblings') pool.intercept({ path: '/!api/2.0/repositories/my-ws/my-repo/deployments?pagelen=100' })
        .reply(200, { values: [{
          release: { commit: { hash: 'abcdef123456'.padEnd(40, '0') } },
          state: { name: 'COMPLETED', status: { name: ['failed deployment', 'pipeline only'].includes(scenario) ? 'FAILED' : 'SUCCESSFUL' } },
        }] }, { headers: { 'content-type': 'application/json' } });
      if (scenario === 'siblings') {
        pool.intercept({ path: '/!api/2.0/repositories/my-ws/my-repo/pullrequests/102/approve', method: 'POST' })
          .reply(200, { status: 'APPROVED' }, { headers: { 'content-type': 'application/json' } });
      }
      if (scenario === 'siblings') {
        pool.intercept({ path: '/!api/2.0/repositories/my-ws/my-repo/commit/111111111111/statuses?pagelen=100' })
          .reply(200, { values: [] }, { headers: { 'content-type': 'application/json' } });
      }
      let commitStatusCallCount = 0;
      pool.intercept({
        path: '/!api/2.0/repositories/my-ws/my-repo/commit/abcdef123456/statuses?pagelen=100',
        method: 'GET',
      }).reply(200, () => {
        commitStatusCallCount++;
        return {
          values: scenario === 'stopped siblings' ? [
            { key: 'pr-dev', name: 'Pipeline - pullrequests: feature/*', state: 'SUCCESSFUL', url: 'https://bitbucket.org/my-ws/my-repo/pipelines/results/42' },
            { key: 'pr-qc', state: 'STOPPED' },
            { key: 'pr-uat', state: 'STOPPED' },
            { key: 'SonarCloud', state: 'SUCCESSFUL' },
          ] : [{
            key: 'ci/build', name: scenario === 'pipeline only' ? 'Pipeline - pullrequests: feature/*' : 'SonarCloud',
            state: scenario === 'pending CI' ? 'INPROGRESS' : 'SUCCESSFUL',
            updated_on: new Date().toISOString(),
          }],
        };
      }, { headers: { 'content-type': 'application/json' } });

      // 5. approvePullRequest
      let approveCalled = false;
      pool.intercept({
        path: '/!api/2.0/repositories/my-ws/my-repo/pullrequests/101/approve',
        method: 'POST',
      }).reply(200, () => {
        approveCalled = true;
        return { status: 'APPROVED' };
      }, { headers: { 'content-type': 'application/json' } });

      // 6. fresh getPullRequest
      pool.intercept({
        path: '/!api/2.0/repositories/my-ws/my-repo/pullrequests/101',
        method: 'GET',
      }).reply(200, {
        id: 101,
        title: 'Feature: optimize pacing',
        state: 'OPEN',
        author: { account_id: 'dev-1', nickname: 'dev1', display_name: 'Dev One' },
        destination: {
          repository: { full_name: 'my-ws/my-repo', slug: 'my-repo' },
          branch: { name: 'main' },
        },
        source: {
          branch: { name: 'feature/pacing' },
          commit: { hash: 'abcdef123456' },
        },
        participants: [{
          user: { account_id: 'acc-123', nickname: 'approver-bot' },
          approved: true,
        }],
      }, { headers: { 'content-type': 'application/json' } });

      // 7. mergePullRequest
      let mergeCalled = false;
      pool.intercept({
        path: '/!api/2.0/repositories/my-ws/my-repo/pullrequests/101/merge?async=true',
        method: 'POST',
      }).reply(200, () => {
        mergeCalled = true;
        return { state: 'MERGED' };
      }, { headers: { 'content-type': 'application/json' } });

      const lease: ExecutionLease = {
        executionId: 'exec-3',
        idempotencyKey: 'idemp-3',
        jobId: 'job-3',
        jobRevision: '1',
        workerId: 'worker-1',
        trigger: 'MANUAL',
        status: 'LEASED',
        scheduledFor: new Date().toISOString(),
        createdAt: new Date().toISOString(),
        lastSequence: 0,
        job: {
          id: 'job-3',
          name: 'Auto Merge Job',
          rules: {
            repositories: ['my-ws/my-repo'],
            authorWhitelist: ['dev1'],
            targetBranches: ['main', 'qc'],
            mergeTargetBranches: ['main'],
            excludeSelf: true,
            ignoreDrafts: true,
            ignoreWithConflicts: true,
          },
          intervalSeconds: 60,
          dryRun: scenario === 'dry run',
          autoMergeOnSuccessfulBuild: !['siblings', 'already approved'].includes(scenario),
        },
        bitbucketConfig: {
          serverType: 'cloud',
          baseUrl: 'https://bitbucket.org/!api/2.0',
          authType: 'session',
          cookie: 'cloud.session.token=xyz',
          csrfToken: 'csrf-123',
        },
      };

      const progressSteps: string[] = [];
      const result = await executor.execute(
        lease,
        JSON.stringify({
          cookie: 'cloud.session.token=xyz',
          csrfToken: 'csrf-123',
        }),
        (entry) => {
          if (entry.flowStep) progressSteps.push(entry.flowStep);
        }
      );

      assert.equal(result.summary.status, 'COMPLETED');
      const expected = ['failed deployment', 'dry run', 'already approved', 'already approved merge'].includes(scenario) ? 0 : scenario === 'siblings' ? 2 : 1;
      assert.equal(result.summary.approved, expected);
      assert.equal(result.summary.skipped, ['siblings', 'failed deployment'].includes(scenario) ? 1 : 0);
      assert.equal(result.summary.wouldApprove, scenario === 'dry run' ? 1 : 0);
      assert.equal(approveCalled, expected > 0);
      const merges = ['merge', 'already approved merge'].includes(scenario);
      assert.equal(mergeCalled, merges);
      assert.equal(result.summary.merged, merges ? 1 : 0);
      assert.equal(result.summary.alreadyApproved, scenario.startsWith('already approved') ? 1 : 0);
      assert.equal(commitStatusCallCount, scenario === 'already approved' ? 0 : 1);
      if (scenario === 'pipeline only') {
        assert.ok(result.logs.some(log => log.failureReason?.includes('deployment has not succeeded')));
      }
      if (scenario === 'stopped siblings') {
        assert.ok(result.logs.some(log => log.failureReason?.includes('stopped builds remain')));
        assert.ok(result.logs.some(log => log.matchedConditions?.some(reason => reason.includes('Pipeline - pullrequests: feature/* passed'))));
      }
      if (scenario !== 'merge') return;

      // VERIFY REALTIME FLOW STEPS:
      assert.ok(progressSteps.includes('SCAN_REPO'), 'Emitted SCAN_REPO flow step');
      assert.ok(progressSteps.includes('MATCH_PR'), 'Emitted MATCH_PR flow step');
      assert.ok(progressSteps.includes('CHECK_CI'), 'Emitted CHECK_CI flow step');
      assert.ok(progressSteps.includes('APPROVE'), 'Emitted APPROVE flow step');
      assert.ok(progressSteps.includes('MERGE'), 'Emitted MERGE flow step');
    });
  }
});
