import crypto from 'node:crypto';
import type {
  ExecutionLease,
  ExecutionResultSummary,
  PullRequest,
  BitbucketUserProfile,
  WorkerLogEntry,
} from '@bitbucket-pr-approver/shared';
import {
  BitbucketCloudClient,
  RuleFilteringEngine,
  matchesPattern,
  matchesRepository,
} from '@bitbucket-pr-approver/backend/runtime';
import type { DeploymentScan } from '@bitbucket-pr-approver/backend/runtime';

export interface WorkerExecutionResult {
  summary: ExecutionResultSummary;
  logs: WorkerLogEntry[];
}

// Space Bitbucket calls across scans, CI checks, approvals, and merge revalidation.
// The queue is process-wide in BitbucketCloudClient, so consecutive jobs on
// this Worker do not start a fresh burst.
const BITBUCKET_REQUEST_INTERVAL_MS = 1_000;

// Stop starting Bitbucket work this long after the lease arrives. The rest of the
// 30 s target covers the step in progress, the last logs, and completion.
export const RUN_BUDGET_MS = 16_000;
const DEFERRED_REASON = 'Hoãn sang lượt sau: hết thời gian của lượt này';
const MAX_REMEMBERED_JOBS = 50;
const USER_TTL_MS = 10 * 60_000;

interface JobProgress {
  /** Pull requests the previous run did not finish, longest waiting first. */
  deferred: string[];
  deployments: Map<string, DeploymentScan>;
}

export class WorkerExecutor {
  private readonly jobs = new Map<string, JobProgress>();
  private readonly users = new Map<string, { user: BitbucketUserProfile; at: number }>();

  constructor(private readonly verificationMode = false) {}

  private buildBitbucketConfig(lease: ExecutionLease, token: string) {
    let cookie = lease.bitbucketConfig.cookie;
    let csrfToken = lease.bitbucketConfig.csrfToken;
    let authType = lease.bitbucketConfig.authType || 'session';

    try {
      const parsed = JSON.parse(token);
      if (typeof parsed === 'object' && parsed !== null) {
        cookie = cookie || parsed.cookie;
        csrfToken = csrfToken || parsed.csrfToken;
        authType = 'session';
      }
    } catch {
      // Not JSON, pass as is
    }

    if (cookie || csrfToken) {
      authType = 'session';
    }

    return {
      ...lease.bitbucketConfig,
      authType,
      token,
      cookie,
      csrfToken,
    };
  }

  private jobProgress(lease: ExecutionLease, user: BitbucketUserProfile): JobProgress {
    // One job can be split into shards with different repositories.
    const key = JSON.stringify([
      lease.jobId, user.accountId || user.uuid || user.username, lease.job.rules.repositories || [],
    ]);
    const progress = this.jobs.get(key) ?? { deferred: [], deployments: new Map() };
    this.jobs.delete(key);
    this.jobs.set(key, progress);
    if (this.jobs.size > MAX_REMEMBERED_JOBS) this.jobs.delete(this.jobs.keys().next().value!);
    return progress;
  }

  async probe(lease: ExecutionLease, token: string): Promise<void> {
    const config = this.buildBitbucketConfig(lease, token);
    const client = new BitbucketCloudClient(config, BITBUCKET_REQUEST_INTERVAL_MS);
    await client.getCurrentUser();
  }

  async execute(
    lease: ExecutionLease,
    token: string,
    onProgress?: (entry: WorkerLogEntry) => Promise<void> | void,
    deadline = Date.now() + RUN_BUDGET_MS
  ): Promise<WorkerExecutionResult> {
    if (this.verificationMode && !lease.job.dryRun) {
      throw Object.assign(new Error('Verification mode rejects live approval jobs'), {
        code: 'VERIFICATION_MODE_LIVE_JOB',
      });
    }

    const startedAt = new Date();
    if (this.verificationMode && (lease.job.rules.repositories || []).length === 0) {
      const completedAt = new Date();
      return {
        logs: [],
        summary: {
          executionId: lease.executionId,
          workerId: lease.workerId,
          jobId: lease.jobId,
          status: 'COMPLETED',
          startedAt: startedAt.toISOString(),
          completedAt: completedAt.toISOString(),
          durationMs: completedAt.getTime() - startedAt.getTime(),
          repositoriesScanned: 0,
          pullRequestsScanned: 0,
          matched: 0,
          approved: 0,
          skipped: 0,
          failed: 0,
          alreadyApproved: 0,
        },
      };
    }
    const config = this.buildBitbucketConfig(lease, token);
    const client = new BitbucketCloudClient(config, BITBUCKET_REQUEST_INTERVAL_MS);
    const userKey = crypto.createHash('sha256').update(JSON.stringify(config)).digest('hex');
    const known = this.users.get(userKey);
    let currentUser: BitbucketUserProfile;
    if (known && Date.now() - known.at < USER_TTL_MS) {
      currentUser = known.user;
    } else {
      this.users.delete(userKey);
      currentUser = await client.getCurrentUser();
      this.users.set(userKey, { user: currentUser, at: Date.now() });
      if (this.users.size > MAX_REMEMBERED_JOBS) this.users.delete(this.users.keys().next().value!);
    }
    const workspaces = this.resolveWorkspaces(currentUser, lease);
    const logs: WorkerLogEntry[] = [];
    let sequence = lease.lastSequence;
    let pullRequestsScanned = 0;
    let matched = 0;
    let approved = 0;
    let merged = 0;
    let wouldApprove = 0;
    let skipped = 0;
    let failed = 0;
    let alreadyApproved = 0;
    const repositoriesSeen = new Set<string>();
    const checksBySource = new Map<string, Awaited<ReturnType<BitbucketCloudClient['getCommitChecks']>>>();
    let rateLimitReason: string | undefined;
    let rateLimitRetryAfterSeconds: number | undefined;
    const progress = this.jobProgress(lease, currentUser);
    const queue: Array<{
      pullRequest: PullRequest;
      key: string;
      repoFullName: string;
      evaluation: ReturnType<typeof RuleFilteringEngine.evaluate>;
      mergeAllowed: boolean;
      rank: number;
    }> = [];
    const mergeBranches = lease.job.rules.mergeTargetBranches || [];
    const mergeRequested = !lease.job.dryRun && Boolean(lease.job.autoMergeOnSuccessfulBuild);
    let scanError: { error: unknown } | undefined;
    let listed = 0;

    for (const workspace of workspaces) {
      const scanLog: WorkerLogEntry = {
        id: crypto.randomUUID(),
        workerId: lease.workerId,
        executionId: lease.executionId,
        jobId: lease.jobId,
        sequence: ++sequence,
        status: 'SCANNING_REPO',
        flowStep: 'SCAN_REPO',
        timestamp: new Date().toISOString(),
        repository: workspace,
        matchedConditions: [`Loading open pull requests in workspace ${workspace}`],
      };
      logs.push(scanLog);
      if (onProgress) await onProgress(scanLog);

      let pullRequests: PullRequest[];
      try {
        pullRequests = await client.listWorkspaceOpenPullRequests(workspace, currentUser.uuid);
      } catch (error: any) {
        if (error.code !== 'RATE_LIMITED') {
          // Still handle the workspaces already listed, then report this error.
          scanError = { error };
          break;
        }
        rateLimitReason = error.message;
        rateLimitRetryAfterSeconds = error.details?.rateLimitReset;
        failed++;
        break;
      }
      listed += pullRequests.length;
      for (const pullRequest of pullRequests) {
        const repository = pullRequest.repository;
        const repoFullName = `${repository.projectOrWorkspace}/${repository.slug}`;
        if (!matchesRepository(repoFullName, lease.job.rules.repositories || [])) continue;
        repositoriesSeen.add(repoFullName);
        pullRequestsScanned++;
        const evaluation = RuleFilteringEngine.evaluate(pullRequest, lease.job.rules, currentUser);
        if (evaluation.matched) matched++;
        const mergeAllowed = mergeRequested &&
          mergeBranches.some((branch) => matchesPattern(pullRequest.targetBranch.name, branch));
        const key = `${repoFullName}#${pullRequest.id}`;
        // Results that need no request first, then unfinished work from the last
        // run, then approvals, then pull requests that only wait for a merge.
        const waiting = progress.deferred.indexOf(key);
        const rank = !evaluation.matched || (evaluation.isAlreadyApproved && !mergeAllowed) ? -1
          : waiting >= 0 ? waiting
          : progress.deferred.length + (evaluation.isAlreadyApproved ? 1 : 0);
        queue.push({ pullRequest, key, repoFullName, evaluation, mergeAllowed, rank });
      }
    }

    // An expired login or lost access can look like an empty or failed list, so
    // check the account again on the next run.
    if (!rateLimitReason && (scanError || listed === 0)) this.users.delete(userKey);

    queue.sort((left, right) => left.rank - right.rank);
    const notStarted: string[] = [];
    const unfinished: string[] = [];
    let started = 0;
    // The first pull request always runs, so a slow start cannot defer everything forever.
    const outOfTime = () => started > 1 && Date.now() >= deadline;
    if (!rateLimitReason) {
      for (const { pullRequest, key: pullRequestKey, repoFullName, evaluation, mergeAllowed, rank } of queue) {
        const repository = pullRequest.repository;
        if (rateLimitReason) {
          if (rank >= 0) notStarted.push(pullRequestKey);
          continue;
        }
        let status: WorkerLogEntry['status'] = 'SKIPPED';
        let flowStep: import('@bitbucket-pr-approver/shared').FlowStep = 'MATCH_PR';
        let providerErrorCode: string | undefined;
        let failureReason = evaluation.failureReason;

        if (!evaluation.matched) {
          skipped++;
          flowStep = 'MATCH_PR';
        } else if (evaluation.isAlreadyApproved && !mergeAllowed) {
          // Nothing left to do for this PR, so do not spend requests on its CI.
          status = 'ALREADY_APPROVED';
          flowStep = 'APPROVE';
          alreadyApproved++;
          if (mergeRequested) failureReason = `Merge not allowed for target branch '${pullRequest.targetBranch.name}'`;
        } else if (started > 0 && Date.now() >= deadline) {
          skipped++;
          failureReason = DEFERRED_REASON;
          notStarted.push(pullRequestKey);
        } else {
          started++;
          // Emit MATCH_PR event
          const matchLog = this.toLog(
            lease,
            pullRequest,
            ++sequence,
            'MATCHING_PR',
            evaluation.reasons,
            undefined,
            undefined,
            'MATCH_PR'
          );
          logs.push(matchLog);
          if (onProgress) await onProgress(matchLog);

          try {
            const commitHash = pullRequest.sourceBranch.commitHash;
            // Emit CHECKING_CI event
            const checkingCiLog = this.toLog(
              lease,
              pullRequest,
              ++sequence,
              'CHECKING_CI',
              [`Checking PR pipelines and deployment for commit ${commitHash ? commitHash.slice(0, 10) : 'unknown'}`],
              undefined,
              undefined,
              'CHECK_CI'
            );
            logs.push(checkingCiLog);
            if (onProgress) await onProgress(checkingCiLog);

            const source = pullRequest.sourceBranch.name;
            const key = JSON.stringify([repoFullName, source, commitHash]);
            let checks = checksBySource.get(key);
            if (commitHash && !checks) {
              checks = await client.getCommitChecks(repository, commitHash, source);
              checksBySource.set(key, checks);
            }
            const checkDeployment = () => commitHash
              ? client.checkDeployment(repository, commitHash, progress.deployments, deadline, checks?.version)
              : Promise.resolve('NOT_FOUND' as const);
            // Only a merge is left and CI already rules it out, so evidence would not change anything.
            const waitsForCi = Boolean(commitHash) && evaluation.isAlreadyApproved && checks?.ci !== 'SUCCESSFUL';
            const deployment = checks?.pipeline || waitsForCi ? undefined : await checkDeployment();
            const evidence = checks?.pipeline || (deployment === 'SUCCESSFUL' ? 'Deployment' : undefined);
            if (evidence) evaluation.reasons.push(`${evidence} passed for ${commitHash}`);
            if (!evidence && !waitsForCi) {
              status = 'SKIPPED';
              flowStep = 'CHECK_CI';
              skipped++;
              if (deployment === 'INCOMPLETE') {
                failureReason = DEFERRED_REASON;
                unfinished.push(pullRequestKey);
              } else {
                failureReason = `No successful PR pipeline or deployment found for source commit ${commitHash || "unknown"}`;
              }
            } else if (evaluation.isAlreadyApproved) {
              status = 'ALREADY_APPROVED';
              flowStep = 'APPROVE';
              alreadyApproved++;
            } else if (lease.job.dryRun) {
              status = 'DRY_RUN';
              flowStep = 'APPROVE';
              wouldApprove++;
            } else {
              await client.approvePullRequest(repository, pullRequest.id);
              status = 'APPROVED';
              flowStep = 'APPROVE';
              approved++;

              const approveLog = this.toLog(
                lease,
                pullRequest,
                ++sequence,
                'APPROVED',
                [`Approved pull request #${pullRequest.id}`],
                undefined,
                undefined,
                'APPROVE'
              );
              logs.push(approveLog);
              if (onProgress) await onProgress(approveLog);
            }

            if ((evidence || waitsForCi) && commitHash && mergeRequested) {
              if (!mergeAllowed) {
                failureReason = `Merge not allowed for target branch '${pullRequest.targetBranch.name}'`;
              } else {
                const ci = checks?.ci ?? 'PENDING';
                if (ci !== 'SUCCESSFUL') {
                  failureReason = ci === 'STOPPED'
                    ? 'Merge deferred: stopped builds remain on this commit, no failed or running builds'
                    : ci === 'FAILED' ? 'Merge deferred: a build failed' : 'Merge deferred: CI still pending or unavailable';
                } else {
                  const deployed = deployment ?? await checkDeployment();
                  if (deployed === 'NOT_FOUND') {
                    failureReason = 'Merge deferred: PR pipeline passed but deployment has not succeeded';
                  } else if (deployed === 'INCOMPLETE' || outOfTime()) {
                    failureReason = DEFERRED_REASON;
                    unfinished.push(pullRequestKey);
                  } else {
                    const fresh = await client.getPullRequest(repository, pullRequest.id);
                    const freshEvaluation = RuleFilteringEngine.evaluate(fresh, lease.job.rules, currentUser);
                    if (fresh.state !== 'OPEN' || fresh.sourceBranch.commitHash !== commitHash ||
                        !freshEvaluation.matched || !freshEvaluation.isAlreadyApproved ||
                        !mergeBranches.some((branch) => matchesPattern(fresh.targetBranch.name, branch))) {
                      failureReason = 'Merge deferred: PR, source commit, rules, or Bitbucket approval changed after the scan';
                    } else {
                      // Duplicate CI re-check removed: commitHash is validated identical and CI build was already confirmed SUCCESSFUL
                      await client.mergePullRequest(repository, pullRequest.id);
                      status = 'MERGED';
                      flowStep = 'MERGE';
                      merged++;
                      failureReason = undefined;
                    }
                  }
                }
              }
            }
          } catch (error: any) {
            status = 'FAILED';
            failed++;
            providerErrorCode = error.code || 'APPROVAL_OR_MERGE_FAILED';
            if (providerErrorCode?.startsWith('AUTH_')) this.users.delete(userKey);
            failureReason = error.message;
            if (providerErrorCode === 'RATE_LIMITED') {
              rateLimitReason = error.message;
              rateLimitRetryAfterSeconds = error.details?.rateLimitReset;
            }
          }
        }

        const terminalLog = this.toLog(
          lease,
          pullRequest,
          ++sequence,
          status,
          evaluation.reasons,
          failureReason,
          providerErrorCode,
          flowStep
        );
        logs.push(terminalLog);
        if (onProgress) await onProgress(terminalLog);
      }
      progress.deferred = [...notStarted, ...unfinished];
    }
    if (scanError) throw scanError.error;

    const completedAt = new Date();
    return {
      logs,
      summary: {
        executionId: lease.executionId,
        workerId: lease.workerId,
        jobId: lease.jobId,
        status: failed > 0 ? 'FAILED' : 'COMPLETED',
        startedAt: startedAt.toISOString(),
        completedAt: completedAt.toISOString(),
        durationMs: completedAt.getTime() - startedAt.getTime(),
        repositoriesScanned: repositoriesSeen.size,
        pullRequestsScanned,
        matched,
        approved,
        merged,
        wouldApprove,
        skipped,
        failed,
        alreadyApproved,
        failureReason: rateLimitReason,
        failureCode: rateLimitReason ? 'RATE_LIMITED' : undefined,
        rateLimitRetryAfterSeconds,
      },
    };
  }

  private resolveWorkspaces(currentUser: BitbucketUserProfile, lease: ExecutionLease): string[] {
    const rules = lease.job.rules.repositories || [];
    const available = currentUser.workspaces?.map((workspace) => workspace.slug) || [];
    const workspaces = new Set<string>();
    for (const rule of rules) {
      const separator = rule.indexOf('/');
      if (separator < 1) continue;
      const pattern = rule.slice(0, separator).trim();
      if (!pattern) continue;
      if (!pattern.includes('*') && !pattern.includes('?') && !pattern.startsWith('regex:')) {
        workspaces.add(pattern);
      } else {
        for (const workspace of available) {
          if (matchesPattern(workspace, pattern)) workspaces.add(workspace);
        }
      }
    }
    return [...workspaces];
  }

  private toLog(
    lease: ExecutionLease,
    pullRequest: PullRequest,
    sequence: number,
    status: WorkerLogEntry['status'],
    matchedConditions: string[],
    failureReason?: string,
    providerErrorCode?: string,
    flowStep?: import('@bitbucket-pr-approver/shared').FlowStep
  ): WorkerLogEntry {
    return {
      id: crypto.randomUUID(),
      workerId: lease.workerId,
      executionId: lease.executionId,
      jobId: lease.jobId,
      sequence,
      status,
      flowStep,
      timestamp: new Date().toISOString(),
      repository: `${pullRequest.repository.projectOrWorkspace}/${pullRequest.repository.slug}`,
      prId: pullRequest.id,
      prTitle: pullRequest.title,
      author: pullRequest.author.username,
      sourceBranch: pullRequest.sourceBranch.name,
      targetBranch: pullRequest.targetBranch.name,
      matchedConditions,
      failureReason,
      providerErrorCode,
      retryable: providerErrorCode === 'VPN_REQUIRED',
    };
  }
}
