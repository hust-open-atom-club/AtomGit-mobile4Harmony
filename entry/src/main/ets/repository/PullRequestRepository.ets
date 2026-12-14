import { JSON as ArkJSON } from '@kit.ArkTS';

import { ApiError, ApiErrorKind } from '../common/ApiError';
import { CancellationSignal } from '../common/Cancellation';
import { OffsetPageRequest, Page, PageRequest, nextOffsetRequest, offsetHasMore } from '../common/Pager';
import { HttpResult } from '../network/HttpClient';
import { HttpPort } from '../network/HttpPort';
import { HttpMethod } from '../network/NetworkPolicy';
import { RequestSpec, kv } from '../network/RequestSpec';
import {
  ApprovalReviewer,
  CollaborationComment,
  MergeGateStatus,
  PullRequestApprover,
  PullRequestCommit,
  PullRequestDetail,
  PullRequestFile,
  PullRequestMergeState,
  RepositoryItemRef
} from '../model/CollaborationEntities';
import {
  CollaborationRole,
  PullRequestPolicy,
  PullRequestPolicyUpdate
} from '../model/PullRequestSettings';
import {
  ActionEligibility,
  ActionLock,
  approveBlockedText,
  evaluateApprove,
  evaluateMerge,
  isApprovalAccepted,
  isPullRequestMerged,
  mergeBlockedText
} from '../model/PullRequestAction';
import {
  ApprovePullRequestOptions,
  DEFAULT_MAX_PR_COMMITS,
  MergePullRequestOptions,
  PullRequestCommitsOptions,
  PullRequestFilesOptions,
  PullRequestRepository
} from './Ports';

interface UserApiDto {
  id?: string | number;
  login?: string;
  name?: string;
  html_url?: string;
}

interface BranchApiDto {
  ref?: string;
  sha?: string;
}

interface ApprovalReviewerApiDto {
  id?: string | number;
  login?: string;
  name?: string;
  accept?: boolean;
  accept_status?: string | boolean;
}

interface MergeReasonApiDto {
  merged_by_user_passed?: string;
  conflict_passed?: string;
  branch_missing_passed?: string;
  non_ff_passed?: string;
  mr_state_passed?: string;
  work_in_progress_passed?: string;
  resolve_discussion_passed?: string;
  ci_state_passed?: string;
  merge_by_self_passed?: string;
  approval_reviewers_required_passed?: string;
  approval_approvers_required_passed?: string;
  approval_testers_required_passed?: string;
}

interface MergeRequestSwitchApiDto {
  merge_method?: string;
}

interface MergeStateApiDto {
  merge_request_id?: number;
  merge_request_switch?: MergeRequestSwitchApiDto;
  state?: boolean;
  status_without_user_auth?: boolean;
  conflict_passed?: boolean;
  branch_missing_passed?: boolean;
  non_ff_passed?: boolean;
  mr_state_passed?: boolean;
  merged_by_user_passed?: boolean;
  work_in_progress_passed?: boolean;
  resolve_discussion_passed?: boolean;
  ci_state_passed?: boolean;
  merge_by_self_passed?: boolean;
  can_force_merge?: boolean;
  approval_reviewers_required_passed?: boolean;
  approval_approvers_required_passed?: boolean;
  approval_testers_required_passed?: boolean;
  reason?: MergeReasonApiDto;
}

interface PullRequestApiDto {
  id?: string | number;
  number?: string | number;
  title?: string;
  body?: string;
  state?: string;
  html_url?: string;
  web_url?: string;
  updated_at?: string;
  user?: UserApiDto;
  draft?: boolean;
  merged?: boolean;
  merged_at?: string;
  mergeable?: boolean;
  can_merge_check?: boolean;
  head?: BranchApiDto;
  base?: BranchApiDto;
  approval_reviewers?: ApprovalReviewerApiDto[];
  assignees?: PullRequestApproverApiDto[];
  testers?: PullRequestApproverApiDto[];
  notes?: number;
  comments?: number;
  mergeable_state?: MergeStateApiDto;
}

interface PullRequestApproverApiDto {
  id?: string | number;
  login?: string;
  name?: string;
  accept?: boolean | string;
  accept_status?: string | boolean;
  assignee?: boolean;
  code_owner?: boolean;
}

interface CommentApiDto {
  id?: string | number;
  body?: string;
  html_url?: string;
  created_at?: string;
  user?: UserApiDto;
  comment_type?: string;
  discussion_id?: string;
  parent_id?: string;
  resolved?: boolean;
  reply?: CommentApiDto[];
}

interface PullRequestFilePatchApiDto {
  diff?: string;
  old_path?: string;
  new_path?: string;
  added_lines?: number;
  removed_lines?: number;
  too_large?: boolean;
  new_file?: boolean;
  renamed_file?: boolean;
  deleted_file?: boolean;
}

interface PullRequestFileApiDto {
  sha?: string;
  filename?: string;
  status?: string;
  additions?: number;
  deletions?: number;
  too_large?: boolean;
  patch?: PullRequestFilePatchApiDto;
}

interface CommitAuthorApiDto {
  login?: string;
  name?: string;
  email?: string;
  date?: string;
}

interface PullRequestCommitInnerApiDto {
  message?: string;
  author?: CommitAuthorApiDto;
}

interface PullRequestCommitApiDto {
  sha?: string;
  html_url?: string;
  commit?: PullRequestCommitInnerApiDto;
  author?: UserApiDto;
}

interface CurrentUserApiDto {
  login?: string;
  name?: string;
}

interface PullRequestPolicySettingApiDto {
  approval_required_reviewers?: number;
  approval_required_reviewers_enable?: boolean;
  approval_required_approvers?: number;
  approval_required_testers?: number;
}

interface PullRequestPolicyApiDto {
  merge_request_setting?: PullRequestPolicySettingApiDto;
}

export const PR_HEAD_MISMATCH_MESSAGE: string =
  'Pull Request 的 head 已变更，请先 Review 最新 head 再 Approve。';
export const APPROVAL_READBACK_UNCONFIRMED_MESSAGE: string =
  'Approve 已提交，但无法确认 Approve 状态。';
export const PR_MERGE_HEAD_MISMATCH_MESSAGE: string =
  'Pull Request 的 head 已变更，请先 Review 最新 head 再 Merge。';
export const PR_MERGE_UNCONFIRMED_MESSAGE: string =
  'Merge 已提交，但无法确认已合并状态。';
export const PR_CLOSE_UNCONFIRMED_MESSAGE: string =
  '关闭已提交，但无法确认已关闭状态。';

/** Reviewer/role eligibility rejected before any approval write is sent. */
export class PullRequestApproveBlockedError extends ApiError {
  readonly eligibility: ActionEligibility;

  constructor(eligibility: ActionEligibility) {
    super(ApiErrorKind.Conflict, 409, 0, approveBlockedText(eligibility), '', '/pulls/review');
    this.eligibility = eligibility;
  }
}

/** A definite 4xx rejection: the write certainly did not take effect. */
export class PullRequestWriteRejectedError extends ApiError {
  readonly cause: ApiError;

  constructor(cause: ApiError) {
    super(cause.kind, cause.status, cause.errorCode, cause.message, cause.traceId,
      cause.endpoint, cause.serverAuthored);
    this.cause = cause;
  }
}

/** The write may have reached the server but its outcome could not be verified. */
export class PullRequestActionUnknownError extends ApiError {
  readonly cause: ApiError;
  readonly stage: string;

  constructor(cause: ApiError, stage: string) {
    super(cause.kind, cause.status, cause.errorCode, cause.message, cause.traceId,
      cause.endpoint, cause.serverAuthored);
    this.cause = cause;
    this.stage = stage;
  }
}

/** A recognizable ApiError for the expected-head guard. */
export class PullRequestHeadMismatchError extends ApiError {
  readonly expectedHeadSha: string;
  readonly currentHeadSha: string;

  constructor(expectedHeadSha: string, currentHeadSha: string) {
    super(ApiErrorKind.Conflict, 409, 409, PR_HEAD_MISMATCH_MESSAGE, '', '');
    this.expectedHeadSha = expectedHeadSha;
    this.currentHeadSha = currentHeadSha;
  }
}

/** A recognizable server gate failure before any merge write is sent. */
export class PullRequestMergeBlockedError extends ApiError {
  constructor(reason: string) {
    super(ApiErrorKind.Conflict, 409, 0, reason, '', '');
  }
}

/** The PR changed between the reviewed head and the merge preflight. */
export class PullRequestMergeHeadMismatchError extends ApiError {
  readonly expectedHeadSha: string;
  readonly currentHeadSha: string;

  constructor(expectedHeadSha: string, currentHeadSha: string) {
    super(ApiErrorKind.Conflict, 409, 0, PR_MERGE_HEAD_MISMATCH_MESSAGE, '', '');
    this.expectedHeadSha = expectedHeadSha;
    this.currentHeadSha = currentHeadSha;
  }
}

/**
 * AtomGit v5 pull request adapter.
 *
 * Evidence:
 * - GET/POST /repos/{owner}/{repo}/pulls[/{number}]
 * - GET /repos/{owner}/{repo}/pulls/{number}/comments?page&per_page&comment_type
 * - GET /repos/{owner}/{repo}/pulls/{number}/files (patch.diff)
 * - GET /repos/{owner}/{repo}/pulls/{number}/commits?page&per_page
 * - POST /repos/{owner}/{repo}/pulls/{number}/review with {"force": boolean}
 * - PATCH /repos/{owner}/{repo}/pulls/{number} with {"state": "closed"}
 */
export class PullRequestApiRepository implements PullRequestRepository {
  private readonly http: HttpPort;
  private knownCurrentUserLogin: string;

  constructor(http: HttpPort, currentUserLogin: string = '') {
    this.http = http;
    this.knownCurrentUserLogin = currentUserLogin.trim();
  }

  setCurrentUser(login: string): void {
    this.knownCurrentUserLogin = login.trim();
  }

  async pullRequest(ref: RepositoryItemRef, cancel?: CancellationSignal): Promise<PullRequestDetail> {
    return this.fetchPullRequest(ref, cancel);
  }

  async pullRequestComments(ref: RepositoryItemRef, request: PageRequest, commentType?: string,
    cancel?: CancellationSignal): Promise<Page<CollaborationComment>> {
    const offset = request instanceof OffsetPageRequest
      ? request : new OffsetPageRequest(1, 20);
    const query: string[] = [
      kv('page', offset.page),
      kv('per_page', offset.perPage),
      kv('direction', 'desc')
    ];
    if (commentType !== undefined && commentType.trim().length > 0) {
      query.push(kv('comment_type', commentType.trim()));
    }
    const path = this.commentsPath(ref);
    const spec = new RequestSpec(HttpMethod.GET, path, query, false, true);
    const res = await this.http.request(spec, cancel);
    const list = this.parseArray(res, path);
    const comments: CollaborationComment[] = [];
    for (const item of list) {
      this.appendComment(comments, item as CommentApiDto, '');
    }
    const hasMore = offsetHasMore(list.length, offset.perPage);
    return new Page<CollaborationComment>(comments, offset,
      nextOffsetRequest(offset, hasMore));
  }

  async pullRequestFiles(ref: RepositoryItemRef, options?: PullRequestFilesOptions,
    cancel?: CancellationSignal): Promise<PullRequestFile[]> {
    const safe = options === undefined ? new PullRequestFilesOptions() : options;
    const path = this.filesPath(ref);
    const spec = new RequestSpec(HttpMethod.GET, path, [], false, true);
    const res = await this.http.request(spec, cancel);
    const list = this.parseArray(res, path);
    const files: PullRequestFile[] = [];
    const limit = Math.min(list.length, safe.maxFiles);
    for (let i = 0; i < limit; i++) {
      files.push(this.toPullRequestFile(list[i] as PullRequestFileApiDto, safe.maxPatchChars));
    }
    return files;
  }

  async pullRequestCommits(ref: RepositoryItemRef, options?: PullRequestCommitsOptions,
    cancel?: CancellationSignal): Promise<PullRequestCommit[]> {
    const safe = options === undefined ? new PullRequestCommitsOptions() : options;
    const path = this.commitsPath(ref);
    const perPage = Math.min(DEFAULT_MAX_PR_COMMITS, safe.maxCommits);
    const commits: PullRequestCommit[] = [];
    for (let page = 1; commits.length < safe.maxCommits; page++) {
      const query: string[] = [kv('page', page), kv('per_page', perPage)];
      const spec = new RequestSpec(HttpMethod.GET, path, query, false, true);
      const res = await this.http.request(spec, cancel);
      const list = this.parseArray(res, path);
      for (const row of list) {
        if (commits.length >= safe.maxCommits) {
          break;
        }
        commits.push(toPullRequestCommit(row as PullRequestCommitApiDto));
      }
      if (list.length < perPage) {
        break;
      }
    }
    return commits;
  }

  async addPullRequestComment(ref: RepositoryItemRef, body: string,
    cancel?: CancellationSignal): Promise<void> {
    const path = this.commentsPath(ref);
    const payload = JSON.stringify({ body: body });
    const spec = new RequestSpec(HttpMethod.POST, path, [], false, true, payload);
    await this.http.request(spec, cancel);
  }

  async approvePullRequest(ref: RepositoryItemRef, options?: ApprovePullRequestOptions,
    cancel?: CancellationSignal): Promise<PullRequestDetail> {
    const safe = options === undefined ? new ApprovePullRequestOptions() : options;
    const expected = safe.expectedHeadSha.trim();
    const preflight = await this.fetchPullRequest(ref, cancel);
    if (expected.length > 0 && !sameSha(expected, preflight.headSha)) {
      throw new PullRequestHeadMismatchError(expected, preflight.headSha);
    }

    const login = await this.currentUserLogin(cancel);
    const eligibility = evaluateApprove(preflight, login,
      expected.length > 0 ? expected : preflight.headSha, ActionLock.None);
    if (!eligibility.allowed) {
      throw new PullRequestApproveBlockedError(eligibility);
    }

    const path = this.reviewPath(ref);
    const payload = JSON.stringify({ force: safe.force });
    const spec = new RequestSpec(HttpMethod.POST, path, [], false, true, payload);
    try {
      await this.http.request(spec, cancel);
    } catch (err) {
      throw this.writeFailure(err, path);
    }

    // A 200 only means the request was accepted. Confirm both the reviewed
    // head and the authenticated user's reviewer status before returning.
    let readback: PullRequestDetail;
    try {
      readback = await this.fetchPullRequest(ref, cancel);
    } catch (err) {
      throw new PullRequestActionUnknownError(toApiError(err, path), 'readback');
    }
    if (expected.length > 0 && !sameSha(expected, readback.headSha)) {
      throw new PullRequestHeadMismatchError(expected, readback.headSha);
    }
    if (!this.isApprovedBy(readback, login)) {
      throw new PullRequestActionUnknownError(new ApiError(ApiErrorKind.Conflict, 200, 0,
        APPROVAL_READBACK_UNCONFIRMED_MESSAGE, '', path), 'confirm');
    }
    return readback;
  }

  async mergePullRequest(ref: RepositoryItemRef,
    options?: MergePullRequestOptions,
    cancel?: CancellationSignal): Promise<PullRequestDetail> {
    const safe = options === undefined ? new MergePullRequestOptions() : options;
    const preflight = await this.fetchPullRequest(ref, cancel);
    if (safe.expectedHeadSha.length > 0 && !sameSha(safe.expectedHeadSha, preflight.headSha)) {
      throw new PullRequestMergeHeadMismatchError(safe.expectedHeadSha, preflight.headSha);
    }
    const eligibility = evaluateMerge(preflight, ActionLock.None);
    if (!eligibility.allowed) {
      throw new PullRequestMergeBlockedError(mergeBlockedText(eligibility));
    }
    const payload = mergePayload(normalizeMergeMethod(safe.mergeMethod), safe.forceMerge,
      safe.squash);
    const path = this.mergePath(ref);
    const spec = new RequestSpec(HttpMethod.PUT, path, [], false, true, payload, false);
    try {
      await this.http.request(spec, cancel);
    } catch (err) {
      throw this.writeFailure(err, path);
    }
    let readback: PullRequestDetail;
    try {
      readback = await this.fetchPullRequest(ref, cancel);
    } catch (err) {
      throw new PullRequestActionUnknownError(toApiError(err, path), 'readback');
    }
    if (safe.expectedHeadSha.length > 0 && !sameSha(safe.expectedHeadSha, readback.headSha)) {
      throw new PullRequestMergeHeadMismatchError(safe.expectedHeadSha, readback.headSha);
    }
    if (!isPullRequestMerged(readback)) {
      throw new PullRequestActionUnknownError(new ApiError(ApiErrorKind.Conflict, 200, 0,
        PR_MERGE_UNCONFIRMED_MESSAGE, '', path), 'confirm');
    }
    return readback;
  }

  async closePullRequest(ref: RepositoryItemRef,
    cancel?: CancellationSignal): Promise<PullRequestDetail> {
    const path = this.pullRequestPath(ref);
    const spec = new RequestSpec(HttpMethod.PATCH, path, [], false, true,
      JSON.stringify({ state: 'closed' }), false);
    try {
      await this.http.request(spec, cancel);
    } catch (err) {
      throw this.writeFailure(err, path);
    }
    // A 200 only means the request was accepted; confirm the terminal state.
    let readback: PullRequestDetail;
    try {
      readback = await this.fetchPullRequest(ref, cancel);
    } catch (err) {
      throw new PullRequestActionUnknownError(toApiError(err, path), 'readback');
    }
    if (readback.state.trim().toLowerCase() !== 'closed' && !isPullRequestMerged(readback)) {
      throw new PullRequestActionUnknownError(new ApiError(ApiErrorKind.Conflict, 200, 0,
        PR_CLOSE_UNCONFIRMED_MESSAGE, '', path), 'confirm');
    }
    return readback;
  }

  async addPullRequestRole(ref: RepositoryItemRef, role: CollaborationRole,
    logins: string[], cancel?: CancellationSignal): Promise<void> {
    const joined = joinedLogins(logins);
    if (joined.length === 0) {
      throw new ApiError(ApiErrorKind.Parse, 0, 0, 'no logins provided', '', '/roles');
    }
    const path = this.rolePath(ref, role);
    let payload: string;
    if (role === CollaborationRole.Assignee) {
      payload = JSON.stringify({ assignees: joined });
    } else if (role === CollaborationRole.Reviewer) {
      payload = JSON.stringify({ reviewers: joined, add: true });
    } else {
      payload = JSON.stringify({ testers: joined, add: true });
    }
    const spec = new RequestSpec(HttpMethod.POST, path, [], false, true, payload);
    await this.http.request(spec, cancel);
  }

  async removePullRequestRole(ref: RepositoryItemRef, role: CollaborationRole,
    logins: string[], cancel?: CancellationSignal): Promise<void> {
    const joined = joinedLogins(logins);
    if (joined.length === 0) {
      return;
    }
    const path = this.rolePath(ref, role);
    if (role === CollaborationRole.Assignee) {
      const spec = new RequestSpec(HttpMethod.DELETE, path,
        [kv('assignees', joined)], false, true);
      await this.http.request(spec, cancel);
      return;
    }
    const payload = role === CollaborationRole.Reviewer
      ? JSON.stringify({ reviewers: joined })
      : JSON.stringify({ testers: joined });
    const spec = new RequestSpec(HttpMethod.DELETE, path, [], false, true, payload);
    await this.http.request(spec, cancel);
  }

  async setPullRequestMergers(ref: RepositoryItemRef, logins: string[],
    cancel?: CancellationSignal): Promise<void> {
    const joined = joinedLogins(logins);
    if (joined.length === 0) {
      throw new ApiError(ApiErrorKind.Parse, 0, 0, 'no logins provided', '', '/mergers');
    }
    const path = this.pullRequestPath(ref) + '/mergers';
    const spec = new RequestSpec(HttpMethod.PUT, path, [], false, true,
      JSON.stringify({ mergers: joined }));
    await this.http.request(spec, cancel);
  }

  async pullRequestPolicy(owner: string, repo: string,
    cancel?: CancellationSignal): Promise<PullRequestPolicy> {
    const path = '/repos/' + seg(owner) + '/' + seg(repo) + '/pull_request_settings';
    const spec = new RequestSpec(HttpMethod.GET, path, [], false, true);
    const res = await this.http.request(spec, cancel);
    return policyFromDto(this.parseObject(res, path) as PullRequestPolicyApiDto);
  }

  async updatePullRequestPolicy(owner: string, repo: string, update: PullRequestPolicyUpdate,
    cancel?: CancellationSignal): Promise<PullRequestPolicy> {
    const path = '/repos/' + seg(owner) + '/' + seg(repo) + '/pull_request_settings';
    const payload = JSON.stringify({
      approval_required_reviewers_enable: update.requiredReviewers > 0,
      approval_required_reviewers: update.requiredReviewers,
      approval_required_approvers: update.requiredApprovers,
      approval_required_testers: update.requiredTesters
    });
    const spec = new RequestSpec(HttpMethod.PUT, path, [], false, true, payload, false);
    const res = await this.http.request(spec, cancel);
    return policyFromDto(this.parseObject(res, path) as PullRequestPolicyApiDto);
  }

  private rolePath(ref: RepositoryItemRef, role: CollaborationRole): string {
    const base = this.pullRequestPath(ref);
    if (role === CollaborationRole.Assignee) {
      return base + '/assignees';
    }
    if (role === CollaborationRole.Reviewer) {
      return base + '/reviewers';
    }
    return base + '/testers';
  }

  private writeFailure(err: ESObject, endpoint: string): ApiError {
    const cause = toApiError(err, endpoint);
    if (cause.status > 0 && isDefiniteWriteRejection(cause.kind)) {
      return new PullRequestWriteRejectedError(cause);
    }
    return new PullRequestActionUnknownError(cause, 'write');
  }

  private async fetchPullRequest(ref: RepositoryItemRef, cancel?: CancellationSignal):
    Promise<PullRequestDetail> {
    const path = this.pullRequestPath(ref);
    const spec = new RequestSpec(HttpMethod.GET, path, [], false, true);
    const res = await this.http.request(spec, cancel);
    const dto = this.parseObject(res, path) as PullRequestApiDto;
    return this.toPullRequestDetail(ref, dto);
  }

  private async currentUserLogin(cancel?: CancellationSignal): Promise<string> {
    if (this.knownCurrentUserLogin.length > 0) {
      return this.knownCurrentUserLogin;
    }
    const spec = new RequestSpec(HttpMethod.GET, '/user', [], false, true);
    const res = await this.http.request(spec, cancel);
    const dto = this.parseObject(res, '/user') as CurrentUserApiDto;
    const login = stringValue(dto.login, stringValue(dto.name, '')).trim();
    if (login.length === 0) {
      throw new ApiError(ApiErrorKind.Parse, res.status, 0,
        'current user response did not include a login', '', '/user');
    }
    return login;
  }

  private toPullRequestDetail(ref: RepositoryItemRef, dto: PullRequestApiDto): PullRequestDetail {
    const state = normalizePullRequestState(dto.state);
    const mergedAt = stringValue(dto.merged_at, '');
    const reviewers: ApprovalReviewer[] = [];
    const sourceReviewers = dto.approval_reviewers ?? [];
    for (const reviewer of sourceReviewers) {
      const login = stringValue(reviewer.login, '');
      const name = stringValue(reviewer.name, login);
      const status = reviewer.accept_status === undefined
        ? (reviewer.accept === true ? 'true' : '')
        : statusValue(reviewer.accept_status);
      reviewers.push(new ApprovalReviewer(login, name, status));
    }
    const htmlUrl = stringValue(dto.html_url, stringValue(dto.web_url, ''));
    const mergeState = this.toMergeState(dto.mergeable_state);
    const merged = dto.merged === true || state === 'merged' || mergedAt.trim().length > 0;
    const commentCount = dto.notes !== undefined
      ? numberValue(dto.notes) : numberValue(dto.comments);
    const testers: string[] = [];
    for (const tester of dto.testers ?? []) {
      const login = stringValue(tester.login, '');
      if (login.trim().length > 0) {
        testers.push(login.trim());
      }
    }
    return new PullRequestDetail(
      ref,
      stringValue(dto.title, ''),
      stringValue(dto.body, ''),
      state,
      merged,
      mergedAt,
      dto.mergeable === true,
      stringValue(dto.head === undefined ? undefined : dto.head.sha, ''),
      stringValue(dto.base === undefined ? undefined : dto.base.sha, ''),
      htmlUrl,
      stringValue(dto.updated_at, ''),
      stringValue(dto.user === undefined ? undefined : dto.user.login,
        stringValue(dto.user === undefined ? undefined : dto.user.name, '')),
      reviewers,
      dto.draft === true,
      gateStatus(dto.can_merge_check),
      mergeState,
      stringValue(dto.head === undefined ? undefined : dto.head.ref, ''),
      stringValue(dto.base === undefined ? undefined : dto.base.ref, ''),
      toApprovers(dto.assignees),
      mergeMethodOf(dto.mergeable_state),
      commentCount,
      testers
    );
  }

  // Merge permissions and every blocking gate are server-computed for the current viewer.
  private toMergeState(dto: MergeStateApiDto | undefined): PullRequestMergeState {
    if (dto === undefined) {
      return PullRequestMergeState.notReported();
    }
    return new PullRequestMergeState(
      true,
      gateStatus(dto.state),
      gateStatus(dto.merged_by_user_passed),
      gateStatus(dto.status_without_user_auth),
      gateStatus(dto.conflict_passed),
      gateStatus(dto.branch_missing_passed),
      gateStatus(dto.work_in_progress_passed),
      gateStatus(dto.resolve_discussion_passed),
      gateStatus(dto.ci_state_passed),
      approvalGate(dto),
      gateStatus(dto.merge_by_self_passed),
      gateStatus(dto.non_ff_passed),
      dto.can_force_merge === true,
      mergeStateReason(dto)
    );
  }

  private toPullRequestFile(dto: PullRequestFileApiDto, maxPatchChars: number): PullRequestFile {
    const patchDto = dto.patch;
    const filename = stringValue(dto.filename, '');
    const oldPath = stringValue(patchDto === undefined ? undefined : patchDto.old_path, filename);
    const newPath = stringValue(patchDto === undefined ? undefined : patchDto.new_path, filename);
    const tooLarge = dto.too_large === true || (patchDto !== undefined && patchDto.too_large === true);
    const rawPatch = patchDto === undefined ? undefined : normalizeUnifiedPatch(patchDto.diff);
    let patch: string | undefined = rawPatch;
    let truncated = false;
    if (rawPatch !== undefined && rawPatch.length > maxPatchChars) {
      patch = rawPatch.substring(0, maxPatchChars);
      truncated = true;
    }
    const nestedAdditions = numberValue(patchDto === undefined ? undefined : patchDto.added_lines);
    const nestedDeletions = numberValue(patchDto === undefined ? undefined : patchDto.removed_lines);
    const additions = dto.additions === undefined || dto.additions === 0
      ? nestedAdditions : numberValue(dto.additions);
    const deletions = dto.deletions === undefined || dto.deletions === 0
      ? nestedDeletions : numberValue(dto.deletions);
    const status = changeStatus(dto.status, patchDto, tooLarge);
    return new PullRequestFile(newPath, status, additions, deletions, patch, oldPath,
      tooLarge, truncated, stringValue(dto.sha, ''));
  }

  private appendComment(out: CollaborationComment[], dto: CommentApiDto, parentId: string): void {
    const id = stringValue(dto.id, '');
    const parent = parentId.length > 0
      ? parentId : stringValue(dto.parent_id, '');
    const author = stringValue(dto.user === undefined ? undefined : dto.user.login,
      stringValue(dto.user === undefined ? undefined : dto.user.name, ''));
    out.push(new CollaborationComment(
      id,
      stringValue(dto.body, ''),
      author,
      stringValue(dto.html_url, ''),
      stringValue(dto.created_at, ''),
      stringValue(dto.comment_type, ''),
      stringValue(dto.discussion_id, ''),
      parent,
      dto.resolved === true
    ));
    const replies = dto.reply ?? [];
    for (const reply of replies) {
      this.appendComment(out, reply, id);
    }
  }

  private isApprovedBy(detail: PullRequestDetail, login: string): boolean {
    const target = login.trim().toLowerCase();
    if (target.length === 0) {
      return false;
    }
    for (const approver of detail.assignees) {
      if (approver.login.trim().toLowerCase() === target
        && isApprovalAccepted(approver.acceptStatus)) {
        return true;
      }
    }
    return false;
  }

  private parseArray(res: HttpResult, endpoint: string): Object[] {
    const parsed = this.parseOrThrow(res, endpoint);
    if (Array.isArray(parsed)) {
      return parsed as Object[];
    }
    throw new ApiError(ApiErrorKind.Parse, res.status, 0,
      'expected array response', '', endpoint);
  }

  private parseObject(res: HttpResult, endpoint: string): Object {
    const parsed = this.parseOrThrow(res, endpoint);
    if (Array.isArray(parsed) || parsed === null) {
      throw new ApiError(ApiErrorKind.Parse, res.status, 0,
        'expected object response', '', endpoint);
    }
    return parsed as Object;
  }

  private parseOrThrow(res: HttpResult, endpoint: string): Object | Object[] {
    if (res.body.trim().length === 0) {
      throw new ApiError(ApiErrorKind.Parse, res.status, 0,
        'empty json body', '', endpoint);
    }
    let parsed: Object | Object[] | undefined = undefined;
    try {
      parsed = ArkJSON.parse(res.body) as Object | Object[];
    } catch {
      parsed = undefined;
    }
    if (parsed === undefined || parsed === null) {
      throw new ApiError(ApiErrorKind.Parse, res.status, 0,
        'malformed json body', '', endpoint);
    }
    return parsed;
  }

  private pullRequestPath(ref: RepositoryItemRef): string {
    return '/repos/' + seg(ref.owner) + '/' + seg(ref.repo) + '/pulls/' + ref.number.toString();
  }

  private commentsPath(ref: RepositoryItemRef): string {
    return this.pullRequestPath(ref) + '/comments';
  }

  private filesPath(ref: RepositoryItemRef): string {
    return this.pullRequestPath(ref) + '/files';
  }

  private commitsPath(ref: RepositoryItemRef): string {
    return this.pullRequestPath(ref) + '/commits';
  }

  private reviewPath(ref: RepositoryItemRef): string {
    return this.pullRequestPath(ref) + '/review';
  }

  private mergePath(ref: RepositoryItemRef): string {
    return this.pullRequestPath(ref) + '/merge';
  }
}

function toPullRequestCommit(dto: PullRequestCommitApiDto): PullRequestCommit {
  const inner = dto.commit;
  const commitAuthor = inner === undefined ? undefined : inner.author;
  const login = stringValue(commitAuthor === undefined ? undefined : commitAuthor.login,
    stringValue(dto.author === undefined ? undefined : dto.author.login, '')).trim();
  const name = stringValue(commitAuthor === undefined ? undefined : commitAuthor.name,
    login).trim();
  return new PullRequestCommit(
    stringValue(dto.sha, '').trim(),
    stringValue(inner === undefined ? undefined : inner.message, ''),
    login,
    name,
    stringValue(commitAuthor === undefined ? undefined : commitAuthor.date, ''),
    stringValue(dto.html_url, '')
  );
}

/** Create and reopen responses spell the state `opened`; detail reads use `open`. */
function normalizePullRequestState(value: string | undefined): string {
  const normalized = stringValue(value, '').trim().toLowerCase();
  return normalized === 'opened' ? 'open' : normalized;
}

function mergeStateReason(dto: MergeStateApiDto): string {
  const reason = dto.reason;
  if (reason === undefined) {
    return '';
  }
  const candidates: string[] = [
    reasonText(reason.merged_by_user_passed, ''),
    reasonText(reason.mr_state_passed, ''),
    reasonText(reason.conflict_passed, ''),
    reasonText(reason.branch_missing_passed, ''),
    reasonText(reason.work_in_progress_passed, ''),
    reasonText(reason.resolve_discussion_passed, ''),
    reasonText(reason.ci_state_passed, ''),
    reasonText(reason.approval_reviewers_required_passed, ''),
    reasonText(reason.approval_approvers_required_passed, ''),
    reasonText(reason.approval_testers_required_passed, ''),
    reasonText(reason.merge_by_self_passed, ''),
    reasonText(reason.non_ff_passed, '')
  ];
  for (const value of candidates) {
    if (value.length > 0) {
      return value;
    }
  }
  return '';
}

function reasonText(value: string | undefined, fallback: string): string {
  return value === undefined || value.trim().length === 0 ? fallback : value.trim();
}

function gateStatus(value: boolean | undefined): MergeGateStatus {
  if (value === true) {
    return MergeGateStatus.Passed;
  }
  if (value === false) {
    return MergeGateStatus.Failed;
  }
  return MergeGateStatus.NotReported;
}

function approvalGate(dto: MergeStateApiDto): MergeGateStatus {
  const reviewers = gateStatus(dto.approval_reviewers_required_passed);
  const approvers = gateStatus(dto.approval_approvers_required_passed);
  const testers = gateStatus(dto.approval_testers_required_passed);
  if (reviewers === MergeGateStatus.Failed || approvers === MergeGateStatus.Failed
    || testers === MergeGateStatus.Failed) {
    return MergeGateStatus.Failed;
  }
  if (reviewers === MergeGateStatus.Passed && approvers === MergeGateStatus.Passed
    && testers === MergeGateStatus.Passed) {
    return MergeGateStatus.Passed;
  }
  return MergeGateStatus.NotReported;
}

function normalizeMergeMethod(value: string): string {
  const normalized = value.trim().toLowerCase();
  if (normalized === 'merge' || normalized === 'rebase_merge' || normalized === 'ff'
    || normalized === 'squash' || normalized === 'rebase') {
    return normalized;
  }
  return '';
}

function mergeMethodOf(dto: MergeStateApiDto | undefined): string {
  if (dto === undefined || dto.merge_request_switch === undefined) {
    return '';
  }
  return normalizeMergeMethod(stringValue(dto.merge_request_switch.merge_method, ''));
}

function mergePayload(method: string, forceMerge: boolean, squash: boolean): string {
  const base = '"force_merge":' + (forceMerge ? 'true' : 'false')
    + ',"squash":' + (squash ? 'true' : 'false');
  if (method.length === 0) {
    return '{' + base + '}';
  }
  return '{"merge_method":"' + method + '",' + base + '}';
}

function toApprovers(list: PullRequestApproverApiDto[] | undefined): PullRequestApprover[] {
  const result: PullRequestApprover[] = [];
  if (list === undefined) {
    return result;
  }
  for (const item of list) {
    const login = stringValue(item.login, '').trim();
    if (login.length === 0) {
      continue;
    }
    const name = stringValue(item.name, login);
    result.push(new PullRequestApprover(login, name, approverStatus(item),
      item.assignee !== false, item.code_owner === true));
  }
  return result;
}

function approverStatus(dto: PullRequestApproverApiDto): string {
  if (dto.accept_status !== undefined) {
    return statusValue(dto.accept_status);
  }
  if (dto.accept === true) {
    return 'true';
  }
  if (dto.accept === false) {
    return 'pending';
  }
  if (typeof dto.accept === 'string') {
    return dto.accept;
  }
  return '';
}

function isDefiniteWriteRejection(kind: ApiErrorKind): boolean {
  switch (kind) {
    case ApiErrorKind.Unauthorized:
    case ApiErrorKind.Forbidden:
    case ApiErrorKind.NotFound:
    case ApiErrorKind.MethodNotAllowed:
    case ApiErrorKind.Conflict:
    case ApiErrorKind.UnsafeRequest:
    case ApiErrorKind.Unprocessable:
    case ApiErrorKind.RateLimited:
      return true;
    default:
      return false;
  }
}

function toApiError(err: ESObject, endpoint: string): ApiError {
  if (err instanceof ApiError) {
    return err;
  }
  const message = err instanceof Error ? err.message : 'request failed';
  return new ApiError(ApiErrorKind.Unknown, 0, 0, message, '', endpoint);
}

function seg(value: string): string {
  return encodeURIComponent(value);
}

function joinedLogins(logins: string[]): string {
  const seen: Set<string> = new Set<string>();
  const values: string[] = [];
  for (const login of logins) {
    const trimmed = login.trim();
    if (trimmed.length > 0 && !seen.has(trimmed)) {
      seen.add(trimmed);
      values.push(trimmed);
    }
  }
  return values.join(',');
}

function policyFromDto(dto: PullRequestPolicyApiDto): PullRequestPolicy {
  const setting = dto.merge_request_setting;
  if (setting === undefined) {
    return new PullRequestPolicy();
  }
  const reviewers = numberValue(setting.approval_required_reviewers);
  const reviewersEnabled = setting.approval_required_reviewers_enable !== false;
  const approvers = numberValue(setting.approval_required_approvers);
  const testers = numberValue(setting.approval_required_testers);
  return new PullRequestPolicy(
    reviewersEnabled ? Math.max(0, Math.min(5, Math.floor(reviewers))) : 0,
    Math.max(0, Math.floor(approvers)), Math.max(0, Math.floor(testers)));
}

function stringValue(value: string | number | undefined, fallback: string): string {
  if (value === undefined || value === null) {
    return fallback;
  }
  return String(value);
}

function statusValue(value: string | boolean): string {
  return typeof value === 'boolean' ? (value ? 'true' : '') : value;
}

function numberValue(value: number | undefined): number {
  return value === undefined || !Number.isFinite(value) ? 0 : value;
}

function sameSha(left: string, right: string): boolean {
  return left.trim().toLowerCase() === right.trim().toLowerCase();
}

function normalizeUnifiedPatch(raw: string | undefined): string | undefined {
  if (raw === undefined || raw.length === 0) {
    return undefined;
  }
  const text = raw.replace(/\r\n/g, '\n');
  // The files endpoint documents patch.diff as unified diff. Do not present
  // arbitrary text as a diff when an incompatible payload arrives.
  if (text.indexOf('@@') < 0 && text.indexOf('diff --git ') !== 0) {
    return undefined;
  }
  return text;
}

function changeStatus(status: string | undefined,
  patch: PullRequestFilePatchApiDto | undefined, tooLarge: boolean): string {
  const normalized = stringValue(status, '').trim().toLowerCase();
  if (tooLarge) {
    return 'too_large';
  }
  if (normalized === 'binary') {
    return 'binary';
  }
  if (normalized === 'added' || normalized === 'new') {
    return 'added';
  }
  if (normalized === 'deleted' || normalized === 'removed') {
    return 'deleted';
  }
  if (normalized === 'renamed') {
    return 'renamed';
  }
  if (normalized.length > 0) {
    return normalized;
  }
  if (patch !== undefined) {
    if (patch.deleted_file === true) {
      return 'deleted';
    }
    if (patch.renamed_file === true) {
      return 'renamed';
    }
    if (patch.new_file === true) {
      return 'added';
    }
  }
  return 'modified';
}
