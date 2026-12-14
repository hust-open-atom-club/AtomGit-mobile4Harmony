import { ApiError, ApiErrorKind } from '../common/ApiError';
import { CancelToken } from '../network/HttpClient';
import { OffsetPageRequest, Page, PageRequest } from '../common/Pager';
import {
  CollaborationComment,
  MergeGateStatus,
  PullRequestCommit,
  PullRequestDetail,
  PullRequestFile,
  RepositoryItemRef
} from '../model/CollaborationEntities';
import {
  ActionLock,
  ApproverAcceptance,
  approverAcceptance,
  approverRoleLabel,
  approveBlockedText,
  closeBlockedText,
  evaluateApprove,
  evaluateClose,
  evaluateMerge,
  isPullRequestMerged,
  mergeBlockedText,
  reviewRoleLabel,
  ViewerReviewRole,
  viewerReviewRole
} from '../model/PullRequestAction';
import {
  ApprovePullRequestOptions,
  MergePullRequestOptions,
  PullRequestCommitsOptions,
  PullRequestFilesOptions,
  PullRequestRepository
} from '../repository/Ports';
import {
  CollaborationRole,
  PullRequestPolicy,
  PullRequestPolicyUpdate
} from '../model/PullRequestSettings';
import {
  APPROVAL_READBACK_UNCONFIRMED_MESSAGE,
  PR_CLOSE_UNCONFIRMED_MESSAGE,
  PR_HEAD_MISMATCH_MESSAGE,
  PR_MERGE_HEAD_MISMATCH_MESSAGE,
  PR_MERGE_UNCONFIRMED_MESSAGE,
  PullRequestActionUnknownError,
  PullRequestApproveBlockedError,
  PullRequestHeadMismatchError,
  PullRequestMergeBlockedError,
  PullRequestMergeHeadMismatchError
} from '../repository/PullRequestRepository';

export enum ApprovalUiState {
  Idle = 'idle',
  NeedsReview = 'needs_review',
  Approving = 'approving',
  Confirmed = 'confirmed',
  Unconfirmed = 'unconfirmed',
  Unknown = 'unknown'
}

export enum MergeUiState {
  Idle = 'idle',
  Merging = 'merging',
  Confirmed = 'confirmed',
  Unconfirmed = 'unconfirmed',
  Unknown = 'unknown'
}

export enum CloseUiState {
  Idle = 'idle',
  Closing = 'closing',
  Confirmed = 'confirmed',
  Unknown = 'unknown'
}

export const COMMENT_CONFIRMATION_FAILED_MESSAGE: string =
  '评论已提交，但无法在刷新后的评论中确认。';

function emptyDetail(ref: RepositoryItemRef): PullRequestDetail {
  return new PullRequestDetail(ref, '', '', '', false, '', false, '', '', '', '', '');
}

class EmptyPullRequestRepository implements PullRequestRepository {
  async pullRequest(ref: RepositoryItemRef): Promise<PullRequestDetail> {
    return emptyDetail(ref);
  }

  async pullRequestComments(ref: RepositoryItemRef, request: PageRequest):
    Promise<Page<CollaborationComment>> {
    return Page.empty<CollaborationComment>(request);
  }

  async pullRequestFiles(ref: RepositoryItemRef): Promise<PullRequestFile[]> {
    return [];
  }

  async pullRequestCommits(ref: RepositoryItemRef): Promise<PullRequestCommit[]> {
    return [];
  }

  async addPullRequestComment(ref: RepositoryItemRef, body: string): Promise<void> {
  }

  async approvePullRequest(ref: RepositoryItemRef, options?: ApprovePullRequestOptions):
    Promise<PullRequestDetail> {
    return emptyDetail(ref);
  }

  async mergePullRequest(ref: RepositoryItemRef,
    options?: MergePullRequestOptions): Promise<PullRequestDetail> {
    return emptyDetail(ref);
  }

  async closePullRequest(ref: RepositoryItemRef): Promise<PullRequestDetail> {
    return emptyDetail(ref);
  }

  async addPullRequestRole(ref: RepositoryItemRef, role: CollaborationRole,
    logins: string[]): Promise<void> {
  }

  async removePullRequestRole(ref: RepositoryItemRef, role: CollaborationRole,
    logins: string[]): Promise<void> {
  }

  async setPullRequestMergers(ref: RepositoryItemRef, logins: string[]): Promise<void> {
  }

  async pullRequestPolicy(owner: string, repo: string): Promise<PullRequestPolicy> {
    return new PullRequestPolicy();
  }

  async updatePullRequestPolicy(owner: string, repo: string,
    update: PullRequestPolicyUpdate): Promise<PullRequestPolicy> {
    return new PullRequestPolicy(update.requiredReviewers, update.requiredApprovers,
      update.requiredTesters);
  }
}

@ObservedV2
export class PullRequestDetailStore {
  @Trace ref: RepositoryItemRef | undefined = undefined;
  @Trace detail: PullRequestDetail | undefined = undefined;
  @Trace comments: CollaborationComment[] = [];
  @Trace files: PullRequestFile[] = [];
  @Trace commits: PullRequestCommit[] = [];
  @Trace loadingDetail: boolean = false;
  @Trace loadingComments: boolean = false;
  @Trace loadingFiles: boolean = false;
  @Trace loadingCommits: boolean = false;
  @Trace loadingMoreComments: boolean = false;
  @Trace refreshing: boolean = false;
  @Trace sendingComment: boolean = false;
  @Trace approving: boolean = false;
  @Trace merging: boolean = false;
  @Trace mergeState: MergeUiState = MergeUiState.Idle;
  @Trace mergeMessage: string = '';
  @Trace mergeErrorMessage: string = '';
  @Trace mergeReadbackConfirmed: boolean = false;
  @Trace mergeError: ApiError | undefined = undefined;
  @Trace closing: boolean = false;
  @Trace closeState: CloseUiState = CloseUiState.Idle;
  @Trace closeMessage: string = '';
  @Trace closeErrorMessage: string = '';
  @Trace closeError: ApiError | undefined = undefined;
  @Trace commentDraft: string = '';
  @Trace commentSubmissionConfirmed: boolean = false;
  @Trace commentsHasMore: boolean = false;
  @Trace filesAtLimit: boolean = false;
  @Trace commitsAtLimit: boolean = false;
  @Trace approvalNeedsReview: boolean = false;
  @Trace approvalReadbackConfirmed: boolean = false;
  @Trace approvalState: ApprovalUiState = ApprovalUiState.Idle;
  @Trace approvalMessage: string = '';
  @Trace approvalReadbackHeadSha: string = '';
  @Trace detailErrorMessage: string = '';
  @Trace commentsErrorMessage: string = '';
  @Trace filesErrorMessage: string = '';
  @Trace commitsErrorMessage: string = '';
  @Trace commentErrorMessage: string = '';
  @Trace approvalErrorMessage: string = '';
  @Trace detailError: ApiError | undefined = undefined;
  @Trace commentsError: ApiError | undefined = undefined;
  @Trace filesError: ApiError | undefined = undefined;
  @Trace commitsError: ApiError | undefined = undefined;
  @Trace commentError: ApiError | undefined = undefined;
  @Trace approvalError: ApiError | undefined = undefined;
  @Trace managingRoles: boolean = false;
  @Trace manageMessage: string = '';
  @Trace manageError: string = '';
  @Trace policy: PullRequestPolicy | undefined = undefined;
  @Trace policyLoading: boolean = false;

  private readonly dataSource: PullRequestRepository;
  private readonly filesOptions: PullRequestFilesOptions;
  private readonly commitsOptions: PullRequestCommitsOptions = new PullRequestCommitsOptions();
  private readonly commentsPerPage: number;
  private currentUserLogin: string;
  private approvalSucceededCallback: () => void;
  private commentSucceededCallback: (ref: RepositoryItemRef) => void;
  private mergeSucceededCallback: (ref: RepositoryItemRef) => void;
  private closeSucceededCallback: (ref: RepositoryItemRef) => void;
  private roleSucceededCallback: (ref: RepositoryItemRef) => void;
  private reviewedHeadSha: string = '';
  private approvalAttemptHeadSha: string = '';
  private mergeAttemptHeadSha: string = '';
  private commentsNextRequest: PageRequest | undefined = undefined;
  private refreshRevision: number = 0;
  private detailRevision: number = 0;
  private commentsRevision: number = 0;
  private filesRevision: number = 0;
  private commitsRevision: number = 0;
  private commentWriteRevision: number = 0;
  private approvalRevision: number = 0;
  private mergeRevision: number = 0;
  private closeRevision: number = 0;
  private policyRevision: number = 0;
  private roleRevision: number = 0;
  private detailToken: CancelToken | undefined = undefined;
  private commentsToken: CancelToken | undefined = undefined;
  private filesToken: CancelToken | undefined = undefined;
  private commitsToken: CancelToken | undefined = undefined;
  private commentWriteToken: CancelToken | undefined = undefined;
  private approvalToken: CancelToken | undefined = undefined;
  private mergeToken: CancelToken | undefined = undefined;
  private closeToken: CancelToken | undefined = undefined;

  constructor(dataSource: PullRequestRepository, currentUserLogin: string = '',
    commentsPerPage: number = 20, filesOptions: PullRequestFilesOptions = new PullRequestFilesOptions(),
    onApprovalSucceeded: () => void = () => {},
    onCommentSucceeded: (ref: RepositoryItemRef) => void = () => {},
    onMergeSucceeded: (ref: RepositoryItemRef) => void = () => {},
    onCloseSucceeded: (ref: RepositoryItemRef) => void = () => {},
    onRoleSucceeded: (ref: RepositoryItemRef) => void = () => {}) {
    this.dataSource = dataSource;
    this.currentUserLogin = currentUserLogin.trim();
    this.commentsPerPage = Number.isFinite(commentsPerPage) && commentsPerPage >= 1
      ? Math.floor(commentsPerPage) : 20;
    this.filesOptions = filesOptions;
    this.approvalSucceededCallback = onApprovalSucceeded;
    this.commentSucceededCallback = onCommentSucceeded;
    this.mergeSucceededCallback = onMergeSucceeded;
    this.closeSucceededCallback = onCloseSucceeded;
    this.roleSucceededCallback = onRoleSucceeded;
  }

  setCurrentUser(login: string): void {
    this.currentUserLogin = login.trim();
  }

  currentLogin(): string {
    return this.currentUserLogin;
  }

  /** Non-undefined view for builders; the page only renders it after a detail load. */
  detailView(): PullRequestDetail {
    if (this.detail !== undefined) {
      return this.detail;
    }
    const ref = this.ref === undefined
      ? new RepositoryItemRef('', '', 0) : this.ref;
    return emptyDetail(ref);
  }

  setApprovalSucceededCallback(callback: () => void): void {
    this.approvalSucceededCallback = callback;
  }

  setCommentSucceededCallback(callback: (ref: RepositoryItemRef) => void): void {
    this.commentSucceededCallback = callback;
  }

  setMergeSucceededCallback(callback: (ref: RepositoryItemRef) => void): void {
    this.mergeSucceededCallback = callback;
  }

  setCloseSucceededCallback(callback: (ref: RepositoryItemRef) => void): void {
    this.closeSucceededCallback = callback;
  }

  setRoleSucceededCallback(callback: (ref: RepositoryItemRef) => void): void {
    this.roleSucceededCallback = callback;
  }

  async open(ref: RepositoryItemRef): Promise<void> {
    const changed = this.ref === undefined || !sameRef(this.ref, ref);
    if (changed) {
      this.cancelPending();
      this.resetFor(ref);
    }
    await this.refreshAll();
  }

  async refreshAll(): Promise<void> {
    if (this.refreshing || this.ref === undefined) {
      return;
    }
    const revision = ++this.refreshRevision;
    this.refreshing = true;
    await Promise.all([
      this.refreshDetail(),
      this.refreshComments(),
      this.refreshFiles(),
      this.refreshCommits()
    ]);
    if (this.refreshRevision === revision) {
      this.refreshing = false;
    }
  }

  async refreshDetail(): Promise<void> {
    const ref = this.ref;
    if (ref === undefined || this.approving || this.merging || this.closing) {
      return;
    }
    const revision = ++this.detailRevision;
    const token = this.replaceToken(this.detailToken);
    this.detailToken = token;
    this.loadingDetail = true;
    this.detailError = undefined;
    this.detailErrorMessage = '';
    try {
      const next = await this.dataSource.pullRequest(ref, token);
      if (!this.isDetailCurrent(revision, token)) {
        return;
      }
      this.adoptRefreshedDetail(next);
      this.reconcileAfterRefresh(next);
    } catch (err) {
      if (!this.isDetailCurrent(revision, token)) {
        return;
      }
      const apiError = asApiError(err);
      this.detailError = apiError;
      this.detailErrorMessage = apiError.toUserMessage();
    } finally {
      if (this.isDetailCurrent(revision, token)) {
        this.loadingDetail = false;
      }
    }
  }

  async refreshComments(): Promise<void> {
    const ref = this.ref;
    if (ref === undefined) {
      return;
    }
    const revision = ++this.commentsRevision;
    const token = this.replaceToken(this.commentsToken);
    this.commentsToken = token;
    this.loadingComments = true;
    this.commentsError = undefined;
    this.commentsErrorMessage = '';
    try {
      const page = await this.dataSource.pullRequestComments(ref,
        new OffsetPageRequest(1, this.commentsPerPage), undefined, token);
      if (!this.isCommentsCurrent(revision, token)) {
        return;
      }
      this.comments = page.items.slice();
      this.commentsNextRequest = page.nextRequest;
      this.commentsHasMore = page.hasMore;
    } catch (err) {
      if (!this.isCommentsCurrent(revision, token)) {
        return;
      }
      const apiError = asApiError(err);
      this.commentsError = apiError;
      this.commentsErrorMessage = apiError.toUserMessage();
    } finally {
      if (this.isCommentsCurrent(revision, token)) {
        this.loadingComments = false;
        this.loadingMoreComments = false;
      }
    }
  }

  async loadMoreComments(): Promise<void> {
    const ref = this.ref;
    const request = this.commentsNextRequest;
    if (ref === undefined || request === undefined || this.loadingComments
      || this.loadingMoreComments || this.sendingComment) {
      return;
    }
    const revision = ++this.commentsRevision;
    const token = this.replaceToken(this.commentsToken);
    this.commentsToken = token;
    this.loadingMoreComments = true;
    this.commentsError = undefined;
    this.commentsErrorMessage = '';
    try {
      const page = await this.dataSource.pullRequestComments(ref, request, undefined, token);
      if (!this.isCommentsCurrent(revision, token)) {
        return;
      }
      this.comments = mergeComments(this.comments, page.items);
      this.commentsNextRequest = page.nextRequest;
      this.commentsHasMore = page.hasMore;
    } catch (err) {
      if (!this.isCommentsCurrent(revision, token)) {
        return;
      }
      const apiError = asApiError(err);
      this.commentsError = apiError;
      this.commentsErrorMessage = apiError.toUserMessage();
    } finally {
      if (this.isCommentsCurrent(revision, token)) {
        this.loadingMoreComments = false;
      }
    }
  }

  async refreshFiles(): Promise<void> {
    const ref = this.ref;
    if (ref === undefined) {
      return;
    }
    const revision = ++this.filesRevision;
    const token = this.replaceToken(this.filesToken);
    this.filesToken = token;
    this.loadingFiles = true;
    this.filesError = undefined;
    this.filesErrorMessage = '';
    try {
      const files = await this.dataSource.pullRequestFiles(ref, this.filesOptions, token);
      if (!this.isFilesCurrent(revision, token)) {
        return;
      }
      this.files = files.slice();
      this.filesAtLimit = files.length >= this.filesOptions.maxFiles;
    } catch (err) {
      if (!this.isFilesCurrent(revision, token)) {
        return;
      }
      const apiError = asApiError(err);
      this.filesError = apiError;
      this.filesErrorMessage = apiError.toUserMessage();
    } finally {
      if (this.isFilesCurrent(revision, token)) {
        this.loadingFiles = false;
      }
    }
  }

  async refreshCommits(): Promise<void> {
    const ref = this.ref;
    if (ref === undefined) {
      return;
    }
    const revision = ++this.commitsRevision;
    const token = this.replaceToken(this.commitsToken);
    this.commitsToken = token;
    this.loadingCommits = true;
    this.commitsError = undefined;
    this.commitsErrorMessage = '';
    try {
      const commits = await this.dataSource.pullRequestCommits(ref, this.commitsOptions, token);
      if (!this.isCommitsCurrent(revision, token)) {
        return;
      }
      this.commits = commits.slice();
      this.commitsAtLimit = commits.length >= this.commitsOptions.maxCommits;
    } catch (err) {
      if (!this.isCommitsCurrent(revision, token)) {
        return;
      }
      const apiError = asApiError(err);
      this.commitsError = apiError;
      this.commitsErrorMessage = apiError.toUserMessage();
    } finally {
      if (this.isCommitsCurrent(revision, token)) {
        this.loadingCommits = false;
      }
    }
  }

  setCommentDraft(value: string): void {
    this.commentDraft = value;
    if (this.commentErrorMessage.length > 0 && !this.commentSubmissionConfirmed) {
      this.commentErrorMessage = '';
      this.commentError = undefined;
    }
  }

  async sendComment(): Promise<boolean> {
    if (this.sendingComment || this.ref === undefined || this.commentDraft.trim().length === 0) {
      return false;
    }
    const ref = this.ref;
    const body = this.commentDraft;
    const previousIds = commentIds(this.comments);
    const detailRevisionAtStart = this.detailRevision;
    const revision = ++this.commentWriteRevision;
    const token = this.replaceToken(this.commentWriteToken);
    this.commentWriteToken = token;
    this.invalidateCommentsForMutation();
    const commentsRevisionAtStart = this.commentsRevision;
    this.sendingComment = true;
    this.commentSubmissionConfirmed = false;
    this.commentError = undefined;
    this.commentErrorMessage = '';
    try {
      await this.dataSource.addPullRequestComment(ref, body, token);
      if (!this.isCommentWriteCurrent(revision, token)) {
        return false;
      }
      const readback = await this.dataSource.pullRequestComments(ref,
        new OffsetPageRequest(1, this.commentsPerPage), undefined, token);
      if (!this.isCommentWriteCurrent(revision, token)) {
        return false;
      }
      if (!this.containsSubmittedComment(readback.items, body, previousIds)) {
        throw new ApiError(ApiErrorKind.Conflict, 200, 0,
          COMMENT_CONFIRMATION_FAILED_MESSAGE, '', '/pulls/comments');
      }
      if (this.commentsRevision === commentsRevisionAtStart) {
        this.comments = readback.items.slice();
        this.commentsNextRequest = readback.nextRequest;
        this.commentsHasMore = readback.hasMore;
      }
      const currentDetail = this.detail;
      if (currentDetail !== undefined && this.detailRevision === detailRevisionAtStart) {
        this.detail = currentDetail.withCommentCount(currentDetail.commentCount + 1);
      }
      this.commentDraft = '';
      this.commentSubmissionConfirmed = true;
      try {
        this.commentSucceededCallback(ref);
      } catch {
        // A host refresh callback must not turn a confirmed write into a failure.
      }
      return true;
    } catch (err) {
      if (!this.isCommentWriteCurrent(revision, token)) {
        return false;
      }
      const apiError = asApiError(err);
      this.commentError = apiError;
      this.commentErrorMessage = apiError.toUserMessage();
      this.commentSubmissionConfirmed = false;
      return false;
    } finally {
      if (this.isCommentWriteCurrent(revision, token)) {
        this.sendingComment = false;
      }
    }
  }

  markLatestHeadReviewed(): void {
    if (this.detail === undefined || this.approving || this.closing
      || this.approvalState === ApprovalUiState.Unconfirmed
      || this.approvalState === ApprovalUiState.Unknown) {
      return;
    }
    this.reviewedHeadSha = this.detail.headSha;
    this.approvalNeedsReview = false;
    this.approvalState = this.approvalReadbackConfirmed
      ? ApprovalUiState.Confirmed : ApprovalUiState.Idle;
    this.approvalMessage = this.approvalReadbackConfirmed ? 'Approve 已确认。' : '';
    this.approvalErrorMessage = '';
    this.approvalError = undefined;
  }

  reviewRole(): ViewerReviewRole {
    if (this.detail === undefined) {
      return ViewerReviewRole.Unknown;
    }
    return viewerReviewRole(this.detail, this.currentUserLogin);
  }

  reviewStatusLabel(): string {
    return reviewRoleLabel(this.reviewRole());
  }

  approverRole(): ApproverAcceptance {
    if (this.detail === undefined) {
      return ApproverAcceptance.Unknown;
    }
    return approverAcceptance(this.detail, this.currentUserLogin);
  }

  approverStatusLabel(): string {
    return approverRoleLabel(this.approverRole());
  }

  /** Only viewers the server lets merge may manage collaboration roles. */
  canManageCollaboration(): boolean {
    const detail = this.detail;
    return detail !== undefined
      && detail.mergeState.mergedByUser === MergeGateStatus.Passed;
  }

  async loadPolicy(): Promise<boolean> {
    const ref = this.ref;
    if (ref === undefined || this.policyLoading) {
      return false;
    }
    const revision = ++this.policyRevision;
    this.policyLoading = true;
    this.manageError = '';
    try {
      const policy = await this.dataSource.pullRequestPolicy(ref.owner, ref.repo);
      if (revision !== this.policyRevision) {
        return false;
      }
      this.policy = policy;
      return true;
    } catch (err) {
      if (revision === this.policyRevision) {
        this.manageError = asApiError(err).toUserMessage();
      }
      return false;
    } finally {
      if (revision === this.policyRevision) {
        this.policyLoading = false;
      }
    }
  }

  async addRole(role: CollaborationRole, loginsText: string): Promise<boolean> {
    const logins = splitLogins(loginsText);
    if (logins.length === 0) {
      this.manageError = '请输入用户登录名。';
      return false;
    }
    return this.manageRole(role, logins, true);
  }

  async removeRole(role: CollaborationRole, login: string): Promise<boolean> {
    return this.manageRole(role, [login], false);
  }

  async saveMergers(loginsText: string): Promise<boolean> {
    const ref = this.ref;
    const logins = splitLogins(loginsText);
    if (ref === undefined || this.managingRoles) {
      return false;
    }
    if (logins.length === 0) {
      this.manageError = '请输入 Merger 登录名。';
      return false;
    }
    const revision = ++this.roleRevision;
    this.managingRoles = true;
    this.manageMessage = '';
    this.manageError = '';
    try {
      await this.dataSource.setPullRequestMergers(ref, logins);
      if (revision !== this.roleRevision) {
        return false;
      }
      this.manageMessage = '已设置 Merger（服务端不回显该列表）。';
      return true;
    } catch (err) {
      if (revision === this.roleRevision) {
        this.manageError = asApiError(err).toUserMessage();
      }
      return false;
    } finally {
      if (revision === this.roleRevision) {
        this.managingRoles = false;
      }
    }
  }

  async savePolicy(update: PullRequestPolicyUpdate): Promise<boolean> {
    const ref = this.ref;
    if (ref === undefined || this.policyLoading) {
      return false;
    }
    const revision = ++this.policyRevision;
    this.policyLoading = true;
    this.manageMessage = '';
    this.manageError = '';
    try {
      const saved = await this.dataSource.updatePullRequestPolicy(ref.owner, ref.repo, update);
      if (revision !== this.policyRevision) {
        return false;
      }
      this.policy = saved;
      if (saved.requiredReviewers > 0) {
        this.manageMessage = '已保存最低要求：Reviewer ' + saved.requiredReviewers.toString()
          + ' 名、Approver ' + saved.requiredApprovers.toString() + ' 名、测试人 '
          + saved.requiredTesters.toString() + ' 名。';
      } else {
        this.manageMessage = '已保存最低要求：Approver ' + saved.requiredApprovers.toString()
          + ' 名、测试人 ' + saved.requiredTesters.toString() + ' 名。';
      }
      await this.refreshDetail();
      return revision === this.policyRevision;
    } catch (err) {
      if (revision === this.policyRevision) {
        this.manageError = asApiError(err).toUserMessage();
      }
      return false;
    } finally {
      if (revision === this.policyRevision) {
        this.policyLoading = false;
      }
    }
  }

  private async manageRole(role: CollaborationRole, logins: string[],
    add: boolean): Promise<boolean> {
    const ref = this.ref;
    if (ref === undefined || this.managingRoles) {
      return false;
    }
    const revision = ++this.roleRevision;
    this.managingRoles = true;
    this.manageMessage = '';
    this.manageError = '';
    try {
      if (add) {
        await this.dataSource.addPullRequestRole(ref, role, logins);
      } else {
        await this.dataSource.removePullRequestRole(ref, role, logins);
      }
      if (revision !== this.roleRevision) {
        return false;
      }
      await this.refreshDetail();
      if (revision !== this.roleRevision) {
        return false;
      }
      this.manageMessage = '已更新协作角色。';
      this.fireRoleSucceeded(ref);
      return true;
    } catch (err) {
      if (revision === this.roleRevision) {
        this.manageError = asApiError(err).toUserMessage();
      }
      return false;
    } finally {
      if (revision === this.roleRevision) {
        this.managingRoles = false;
      }
    }
  }

  mergeStatusLabel(): string {
    const detail = this.detail;
    if (detail === undefined) {
      return '未知';
    }
    if (isPullRequestMerged(detail)) {
      return '已合并';
    }
    if (detail.state.trim().toLowerCase() !== 'open') {
      return '已关闭';
    }
    if (this.merging) {
      return 'Merge 中';
    }
    if (this.canMerge()) {
      return '可 Merge';
    }
    if (this.mergeState === MergeUiState.Unconfirmed || this.mergeState === MergeUiState.Unknown) {
      return '未知';
    }
    if (detail.mergeState.mergedByUser === MergeGateStatus.Failed) {
      return '无 Merge 权限';
    }
    if (detail.draft) {
      return '草稿';
    }
    if (!detail.mergeable) {
      return '存在冲突';
    }
    if (!detail.mergeState.reported || detail.mergeCheck === MergeGateStatus.NotReported) {
      return '未知';
    }
    return '不可 Merge';
  }

  private approvalLock(): ActionLock {
    if (this.approving || this.closing || this.approvalState === ApprovalUiState.Approving) {
      return ActionLock.InFlight;
    }
    if (this.closeState === CloseUiState.Unknown) {
      return ActionLock.Unknown;
    }
    if (this.approvalState === ApprovalUiState.Unconfirmed) {
      return ActionLock.Unconfirmed;
    }
    if (this.approvalState === ApprovalUiState.Unknown) {
      return ActionLock.Unknown;
    }
    return ActionLock.None;
  }

  private mergeLock(): ActionLock {
    if (this.merging || this.closing || this.approving
      || this.mergeState === MergeUiState.Merging
      || this.approvalState === ApprovalUiState.Approving) {
      return ActionLock.InFlight;
    }
    if (this.closeState === CloseUiState.Unknown) {
      return ActionLock.Unknown;
    }
    if (this.mergeState === MergeUiState.Unconfirmed) {
      return ActionLock.Unconfirmed;
    }
    if (this.mergeState === MergeUiState.Unknown) {
      return ActionLock.Unknown;
    }
    return ActionLock.None;
  }

  private closeLock(): ActionLock {
    if (this.closing || this.approving || this.merging
      || this.closeState === CloseUiState.Closing) {
      return ActionLock.InFlight;
    }
    if (this.closeState === CloseUiState.Unknown
      || this.approvalState === ApprovalUiState.Unconfirmed
      || this.approvalState === ApprovalUiState.Unknown
      || this.mergeState === MergeUiState.Unconfirmed
      || this.mergeState === MergeUiState.Unknown) {
      return ActionLock.Unknown;
    }
    return ActionLock.None;
  }

  canApprove(): boolean {
    const detail = this.detail;
    if (detail === undefined) {
      return false;
    }
    return evaluateApprove(detail, this.currentUserLogin, this.reviewedHeadSha,
      this.approvalLock()).allowed;
  }

  approveBlockedReason(): string {
    const detail = this.detail;
    if (detail === undefined) {
      return '请先刷新 Pull Request 再 Approve。';
    }
    return approveBlockedText(evaluateApprove(detail, this.currentUserLogin,
      this.reviewedHeadSha, this.approvalLock()));
  }

  async approve(expectedHeadSha: string = ''): Promise<boolean> {
    if (this.approving || this.merging || this.closing
      || this.ref === undefined || this.detail === undefined) {
      return false;
    }
    const expected = expectedHeadSha.trim().length > 0
      ? expectedHeadSha.trim() : this.reviewedHeadSha;
    if (expected.length === 0) {
      this.setApprovalFailure(new ApiError(ApiErrorKind.Conflict, 0, 0,
        '请先刷新 Pull Request 再 Approve。', '', '/pulls/approve'));
      return false;
    }
    const initial = evaluateApprove(this.detail, this.currentUserLogin, expected,
      this.approvalLock());
    if (!initial.allowed) {
      this.setApprovalFailure(new PullRequestApproveBlockedError(initial));
      return false;
    }
    const ref = this.ref;
    const reviewedHead = expected;
    const revision = ++this.approvalRevision;
    const token = this.replaceToken(this.approvalToken);
    this.approvalToken = token;
    this.invalidateDetailForMutation();
    this.approving = true;
    this.approvalState = ApprovalUiState.Approving;
    this.approvalAttemptHeadSha = reviewedHead;
    this.approvalMessage = '';
    this.approvalErrorMessage = '';
    this.approvalError = undefined;
    this.approvalReadbackConfirmed = false;
    try {
      const readback = await this.dataSource.approvePullRequest(ref,
        new ApprovePullRequestOptions(false, reviewedHead), token);
      if (!this.isApprovalCurrent(revision, token)) {
        return false;
      }
      this.detail = readback;
      this.approvalReadbackHeadSha = readback.headSha;
      if (!sameSha(reviewedHead, readback.headSha)) {
        const mismatch = new PullRequestHeadMismatchError(reviewedHead, readback.headSha);
        this.approvalNeedsReview = true;
        this.approvalState = ApprovalUiState.NeedsReview;
        this.approvalErrorMessage = PR_HEAD_MISMATCH_MESSAGE;
        this.approvalMessage = PR_HEAD_MISMATCH_MESSAGE;
        this.approvalError = mismatch;
        return false;
      }
      if (approverAcceptance(readback, this.currentUserLogin) !== ApproverAcceptance.Accepted) {
        const unconfirmed = new ApiError(ApiErrorKind.Conflict, 200, 0,
          APPROVAL_READBACK_UNCONFIRMED_MESSAGE, '', '/pulls/review');
        this.approvalState = ApprovalUiState.Unknown;
        this.approvalErrorMessage = APPROVAL_READBACK_UNCONFIRMED_MESSAGE;
        this.approvalMessage = APPROVAL_READBACK_UNCONFIRMED_MESSAGE;
        this.approvalError = unconfirmed;
        return false;
      }
      this.approvalReadbackConfirmed = true;
      this.approvalNeedsReview = false;
      this.approvalState = ApprovalUiState.Confirmed;
      this.approvalMessage = '已通过 Pull Request 回读确认 Approve。';
      this.approvalErrorMessage = '';
      this.approvalError = undefined;
      this.fireApprovalSucceeded();
      return true;
    } catch (err) {
      if (!this.isApprovalCurrent(revision, token)) {
        return false;
      }
      const apiError = asApiError(err);
      if (apiError instanceof PullRequestHeadMismatchError) {
        this.approvalNeedsReview = true;
        this.approvalState = ApprovalUiState.NeedsReview;
        try {
          const latest = await this.dataSource.pullRequest(ref, token);
          if (this.isApprovalCurrent(revision, token)) {
            this.detail = latest;
            this.approvalReadbackHeadSha = latest.headSha;
          }
        } catch {
          // Preserve the original head-mismatch error when the refresh also fails.
        }
      } else if (apiError instanceof PullRequestActionUnknownError) {
        this.approvalState = ApprovalUiState.Unknown;
      } else {
        this.approvalState = ApprovalUiState.Idle;
      }
      this.setApprovalFailure(apiError);
      return false;
    } finally {
      if (this.isApprovalCurrent(revision, token)) {
        this.approving = false;
      }
    }
  }

  canMerge(): boolean {
    const detail = this.detail;
    if (detail === undefined || detail.headSha.trim().length === 0) {
      return false;
    }
    return evaluateMerge(detail, this.mergeLock()).allowed;
  }

  mergeBlockedReason(): string {
    const detail = this.detail;
    if (detail === undefined || detail.headSha.trim().length === 0) {
      return '请先刷新 Pull Request 再 Merge。';
    }
    return mergeBlockedText(evaluateMerge(detail, this.mergeLock()));
  }

  async merge(expectedHeadSha: string = '', mergeMethod: string = '',
    expectedBaseRef: string = ''): Promise<boolean> {
    if (this.merging || this.closing || this.approving
      || this.ref === undefined || this.detail === undefined) {
      return false;
    }
    const expectedHead = expectedHeadSha.trim().length > 0
      ? expectedHeadSha.trim() : this.detail.headSha.trim();
    const requestedMethod = mergeMethod.trim().length > 0
      ? mergeMethod.trim() : this.detail.mergeMethod;
    if (expectedHead.length === 0) {
      this.setMergeFailure(new ApiError(ApiErrorKind.Conflict, 0, 0,
        '请先刷新 Pull Request 再 Merge。', '', '/pulls/merge'));
      return false;
    }
    const expectedBase = expectedBaseRef.trim();
    if (expectedBase.length > 0 && this.detail.baseRef.trim() !== expectedBase) {
      this.setMergeFailure(new ApiError(ApiErrorKind.Conflict, 0, 0,
        'Merge 目标分支已变更，请重新确认。', '', '/pulls/merge'));
      return false;
    }
    const initial = evaluateMerge(this.detail, this.mergeLock());
    if (!initial.allowed) {
      this.setMergeFailure(new ApiError(ApiErrorKind.Conflict, 0, 0,
        mergeBlockedText(initial), '', '/pulls/merge'));
      return false;
    }
    const ref = this.ref;
    const revision = ++this.mergeRevision;
    const token = this.replaceToken(this.mergeToken);
    this.mergeToken = token;
    this.invalidateDetailForMutation();
    this.merging = true;
    this.mergeState = MergeUiState.Merging;
    this.mergeAttemptHeadSha = expectedHead;
    this.mergeMessage = '';
    this.mergeErrorMessage = '';
    this.mergeError = undefined;
    this.mergeReadbackConfirmed = false;
    try {
      const readback = await this.dataSource.mergePullRequest(ref,
        new MergePullRequestOptions(expectedHead, requestedMethod, false, false), token);
      if (!this.isMergeCurrent(revision, token)) {
        return false;
      }
      this.detail = readback;
      if (!isPullRequestMerged(readback)) {
        throw new PullRequestActionUnknownError(new ApiError(ApiErrorKind.Conflict, 200, 0,
          PR_MERGE_UNCONFIRMED_MESSAGE, '', '/pulls/merge'), 'confirm');
      }
      this.mergeReadbackConfirmed = true;
      this.mergeState = MergeUiState.Confirmed;
      this.mergeMessage = '已通过 Pull Request 回读确认 Merge。';
      this.mergeErrorMessage = '';
      this.mergeError = undefined;
      this.fireMergeSucceeded(ref);
      return true;
    } catch (err) {
      if (!this.isMergeCurrent(revision, token)) {
        return false;
      }
      const apiError = asApiError(err);
      this.mergeState = apiError instanceof PullRequestActionUnknownError
        ? MergeUiState.Unknown : MergeUiState.Idle;
      this.setMergeFailure(apiError);
      if (apiError instanceof PullRequestMergeHeadMismatchError) {
        try {
          const latest = await this.dataSource.pullRequest(ref, token);
          if (this.isMergeCurrent(revision, token)) {
            this.adoptRefreshedDetail(latest);
            if (isPullRequestMerged(latest)) {
              this.mergeState = MergeUiState.Confirmed;
              this.mergeReadbackConfirmed = true;
              this.mergeMessage = PR_MERGE_HEAD_MISMATCH_MESSAGE;
              this.mergeErrorMessage = PR_MERGE_HEAD_MISMATCH_MESSAGE;
              this.fireMergeSucceeded(ref);
            }
          }
        } catch {
          // Preserve the original merge mismatch.
        }
      }
      return false;
    } finally {
      if (this.isMergeCurrent(revision, token)) {
        this.merging = false;
      }
    }
  }

  canClose(): boolean {
    const detail = this.detail;
    if (detail === undefined) {
      return false;
    }
    return evaluateClose(detail, this.currentUserLogin, this.closeLock()).allowed;
  }

  closeBlockedReason(): string {
    const detail = this.detail;
    if (detail === undefined) {
      return '请先刷新 Pull Request 再关闭。';
    }
    return closeBlockedText(evaluateClose(detail, this.currentUserLogin, this.closeLock()));
  }

  closeStatusLabel(): string {
    const detail = this.detail;
    if (detail === undefined) {
      return '未知';
    }
    if (isPullRequestMerged(detail)) {
      return '已合并';
    }
    if (detail.state.trim().toLowerCase() !== 'open') {
      return '已关闭';
    }
    if (this.closing) {
      return '关闭中';
    }
    if (this.approving || this.merging) {
      return '暂不可用';
    }
    if (this.closeState === CloseUiState.Unknown
      || this.approvalState === ApprovalUiState.Unconfirmed
      || this.approvalState === ApprovalUiState.Unknown
      || this.mergeState === MergeUiState.Unconfirmed
      || this.mergeState === MergeUiState.Unknown) {
      return '未知';
    }
    return this.canClose() ? '可关闭' : '无权限';
  }

  async close(): Promise<boolean> {
    if (this.closing || this.approving || this.merging
      || this.ref === undefined || this.detail === undefined) {
      return false;
    }
    const initial = evaluateClose(this.detail, this.currentUserLogin, this.closeLock());
    if (!initial.allowed) {
      this.setCloseFailure(new ApiError(ApiErrorKind.Conflict, 0, 0,
        closeBlockedText(initial), '', '/pulls/close'));
      return false;
    }
    const ref = this.ref;
    const revision = ++this.closeRevision;
    const token = this.replaceToken(this.closeToken);
    this.closeToken = token;
    this.invalidateDetailForMutation();
    this.closing = true;
    this.closeState = CloseUiState.Closing;
    this.closeMessage = '';
    this.closeErrorMessage = '';
    this.closeError = undefined;
    try {
      const readback = await this.dataSource.closePullRequest(ref, token);
      if (!this.isCloseCurrent(revision, token)) {
        return false;
      }
      this.adoptRefreshedDetail(readback);
      if (readback.state.trim().toLowerCase() !== 'closed' && !isPullRequestMerged(readback)) {
        throw new PullRequestActionUnknownError(new ApiError(ApiErrorKind.Conflict, 200, 0,
          PR_CLOSE_UNCONFIRMED_MESSAGE, '', '/pulls/close'), 'confirm');
      }
      this.closeState = CloseUiState.Confirmed;
      this.closeMessage = isPullRequestMerged(readback)
        ? '该 Pull Request 已被合并。' : '已关闭 Pull Request。';
      this.closeErrorMessage = '';
      this.closeError = undefined;
      this.fireCloseSucceeded(ref);
      return true;
    } catch (err) {
      if (!this.isCloseCurrent(revision, token)) {
        return false;
      }
      const apiError = asApiError(err);
      this.closeState = apiError instanceof PullRequestActionUnknownError
        ? CloseUiState.Unknown : CloseUiState.Idle;
      this.setCloseFailure(apiError);
      return false;
    } finally {
      if (this.isCloseCurrent(revision, token)) {
        this.closing = false;
      }
    }
  }

  canCheckStatus(): boolean {
    return this.approvalState === ApprovalUiState.Unconfirmed
      || this.approvalState === ApprovalUiState.Unknown
      || this.mergeState === MergeUiState.Unconfirmed
      || this.mergeState === MergeUiState.Unknown
      || this.closeState === CloseUiState.Unknown;
  }

  async checkStatus(): Promise<void> {
    if (this.approving || this.merging || this.closing) {
      return;
    }
    await this.refreshDetail();
  }

  cancelPending(): void {
    this.cancelToken(this.detailToken);
    this.cancelToken(this.commentsToken);
    this.cancelToken(this.filesToken);
    this.cancelToken(this.commitsToken);
    this.cancelToken(this.commentWriteToken);
    this.cancelToken(this.approvalToken);
    this.cancelToken(this.mergeToken);
    this.cancelToken(this.closeToken);
    this.detailToken = undefined;
    this.commentsToken = undefined;
    this.filesToken = undefined;
    this.commitsToken = undefined;
    this.commentWriteToken = undefined;
    this.approvalToken = undefined;
    this.mergeToken = undefined;
    this.closeToken = undefined;
    this.detailRevision++;
    this.commentsRevision++;
    this.filesRevision++;
    this.commitsRevision++;
    this.commentWriteRevision++;
    this.approvalRevision++;
    this.mergeRevision++;
    this.closeRevision++;
    this.policyRevision++;
    this.roleRevision++;
    this.loadingDetail = false;
    this.loadingComments = false;
    this.loadingFiles = false;
    this.loadingCommits = false;
    this.loadingMoreComments = false;
    this.refreshing = false;
    this.sendingComment = false;
    this.approving = false;
    this.merging = false;
    this.closing = false;
    this.policyLoading = false;
    this.managingRoles = false;
    if (this.mergeState === MergeUiState.Merging) {
      this.mergeState = MergeUiState.Unknown;
      this.mergeMessage = 'Merge 状态未知，请先检查状态再重试。';
      this.mergeErrorMessage = this.mergeMessage;
    }
    if (this.approvalState === ApprovalUiState.Approving) {
      this.approvalState = ApprovalUiState.Unknown;
      this.approvalMessage = 'Approve 状态未知，请先检查状态再重试。';
      this.approvalErrorMessage = this.approvalMessage;
    }
    if (this.closeState === CloseUiState.Closing) {
      this.closeState = CloseUiState.Unknown;
      this.closeMessage = '关闭状态未知，请先检查状态再重试。';
      this.closeErrorMessage = this.closeMessage;
    }
  }

  private resetFor(ref: RepositoryItemRef): void {
    this.ref = ref;
    this.detail = undefined;
    this.comments = [];
    this.files = [];
    this.commits = [];
    this.commentDraft = '';
    this.commentSubmissionConfirmed = false;
    this.commentsHasMore = false;
    this.commentsNextRequest = undefined;
    this.filesAtLimit = false;
    this.commitsAtLimit = false;
    this.approvalNeedsReview = false;
    this.approvalReadbackConfirmed = false;
    this.approvalState = ApprovalUiState.Idle;
    this.approvalMessage = '';
    this.approvalReadbackHeadSha = '';
    this.detailErrorMessage = '';
    this.commentsErrorMessage = '';
    this.filesErrorMessage = '';
    this.commitsErrorMessage = '';
    this.commentErrorMessage = '';
    this.approvalErrorMessage = '';
    this.detailError = undefined;
    this.commentsError = undefined;
    this.filesError = undefined;
    this.commitsError = undefined;
    this.commentError = undefined;
    this.approvalError = undefined;
    this.mergeState = MergeUiState.Idle;
    this.mergeMessage = '';
    this.mergeErrorMessage = '';
    this.mergeReadbackConfirmed = false;
    this.mergeError = undefined;
    this.closing = false;
    this.closeState = CloseUiState.Idle;
    this.closeMessage = '';
    this.closeErrorMessage = '';
    this.closeError = undefined;
    this.reviewedHeadSha = '';
    this.approvalAttemptHeadSha = '';
    this.mergeAttemptHeadSha = '';
    this.policyRevision++;
    this.roleRevision++;
    this.managingRoles = false;
    this.manageMessage = '';
    this.manageError = '';
    this.policy = undefined;
    this.policyLoading = false;
  }

  private invalidateDetailForMutation(): void {
    this.cancelToken(this.detailToken);
    this.detailToken = undefined;
    this.detailRevision++;
    this.loadingDetail = false;
  }

  private invalidateCommentsForMutation(): void {
    this.cancelToken(this.commentsToken);
    this.commentsToken = undefined;
    this.commentsRevision++;
    this.loadingComments = false;
    this.loadingMoreComments = false;
  }

  private containsSubmittedComment(items: CollaborationComment[], body: string,
    previousIds: Set<string>): boolean {
    for (const comment of items) {
      if (previousIds.has(comment.id)) {
        continue;
      }
      if (comment.body !== body || comment.id.length === 0) {
        continue;
      }
      if (this.currentUserLogin.length === 0
        || comment.author.trim().toLowerCase() === this.currentUserLogin.toLowerCase()) {
        return true;
      }
    }
    return false;
  }

  private adoptRefreshedDetail(next: PullRequestDetail): void {
    const previous = this.detail;
    this.detail = next;
    if (previous === undefined || this.reviewedHeadSha.length === 0) {
      this.reviewedHeadSha = next.headSha;
      this.approvalNeedsReview = false;
      if (this.approvalState === ApprovalUiState.Idle) {
        this.approvalMessage = '';
      }
      return;
    }
    if (sameSha(previous.headSha, next.headSha)) {
      return;
    }
    this.approvalReadbackConfirmed = false;
    if (this.approvalState === ApprovalUiState.Confirmed
      || this.approvalState === ApprovalUiState.NeedsReview) {
      this.approvalState = ApprovalUiState.Idle;
      this.approvalMessage = '';
    }
    const role = approverAcceptance(next, this.currentUserLogin);
    if (role === ApproverAcceptance.Pending || role === ApproverAcceptance.Accepted
      || role === ApproverAcceptance.Rejected) {
      this.approvalNeedsReview = true;
      this.approvalState = ApprovalUiState.NeedsReview;
      this.approvalMessage = PR_HEAD_MISMATCH_MESSAGE;
    } else {
      this.reviewedHeadSha = next.headSha;
      this.approvalNeedsReview = false;
    }
  }

  private reconcileAfterRefresh(next: PullRequestDetail): void {
    if (this.approving || this.merging || this.closing) {
      return;
    }
    if (this.approvalState === ApprovalUiState.Unconfirmed
      || this.approvalState === ApprovalUiState.Unknown) {
      this.reconcileApproval(next);
    }
    if (this.mergeState === MergeUiState.Unconfirmed || this.mergeState === MergeUiState.Unknown) {
      this.reconcileMerge(next);
    }
    if (this.closeState === CloseUiState.Unknown) {
      this.reconcileClose(next);
    }
  }

  private reconcileApproval(next: PullRequestDetail): void {
    const attemptHead = this.approvalAttemptHeadSha;
    if (attemptHead.length > 0 && !sameSha(attemptHead, next.headSha)) {
      this.approvalNeedsReview = true;
      this.approvalState = ApprovalUiState.NeedsReview;
      this.approvalMessage = PR_HEAD_MISMATCH_MESSAGE;
      this.approvalErrorMessage = '';
      this.approvalError = undefined;
      this.approvalReadbackConfirmed = false;
      return;
    }
    if (approverAcceptance(next, this.currentUserLogin) === ApproverAcceptance.Accepted) {
      this.approvalNeedsReview = false;
      this.approvalState = ApprovalUiState.Confirmed;
      this.approvalMessage = '已通过 Pull Request 回读确认 Approve。';
      this.approvalErrorMessage = '';
      this.approvalError = undefined;
      this.approvalReadbackConfirmed = true;
      this.fireApprovalSucceeded();
      return;
    }
    this.approvalNeedsReview = false;
    this.approvalState = ApprovalUiState.Idle;
    this.approvalMessage = '服务端报告当前 head 没有 Approve，可以重试。';
    this.approvalErrorMessage = '';
    this.approvalError = undefined;
    this.approvalReadbackConfirmed = false;
  }

  private reconcileMerge(next: PullRequestDetail): void {
    if (isPullRequestMerged(next)) {
      this.mergeState = MergeUiState.Confirmed;
      this.mergeMessage = '已通过 Pull Request 回读确认 Merge。';
      this.mergeErrorMessage = '';
      this.mergeError = undefined;
      this.mergeReadbackConfirmed = true;
      this.fireMergeSucceeded(next.ref);
      return;
    }
    const attemptHead = this.mergeAttemptHeadSha;
    this.mergeState = MergeUiState.Idle;
    this.mergeMessage = attemptHead.length > 0 && !sameSha(attemptHead, next.headSha)
      ? PR_MERGE_HEAD_MISMATCH_MESSAGE
      : '服务端报告该 Pull Request 未 Merge，可以重试。';
    this.mergeErrorMessage = '';
    this.mergeError = undefined;
    this.mergeReadbackConfirmed = false;
  }

  private reconcileClose(next: PullRequestDetail): void {
    if (isPullRequestMerged(next)) {
      this.closeState = CloseUiState.Confirmed;
      this.closeMessage = '该 Pull Request 已被合并。';
      this.closeErrorMessage = '';
      this.closeError = undefined;
      this.fireCloseSucceeded(next.ref);
      return;
    }
    if (next.state.trim().toLowerCase() === 'closed') {
      this.closeState = CloseUiState.Confirmed;
      this.closeMessage = '已通过 Pull Request 回读确认关闭。';
      this.closeErrorMessage = '';
      this.closeError = undefined;
      this.fireCloseSucceeded(next.ref);
      return;
    }
    this.closeState = CloseUiState.Idle;
    this.closeMessage = '服务端报告该 Pull Request 仍开启，可以重试。';
    this.closeErrorMessage = '';
    this.closeError = undefined;
  }

  private fireApprovalSucceeded(): void {
    try {
      this.approvalSucceededCallback();
    } catch {
      // A host notification callback must not turn a confirmed write into a failure.
    }
  }

  private fireMergeSucceeded(ref: RepositoryItemRef): void {
    try {
      this.mergeSucceededCallback(ref);
    } catch {
      // A host refresh callback must not turn a confirmed write into a failure.
    }
  }

  private fireCloseSucceeded(ref: RepositoryItemRef): void {
    try {
      this.closeSucceededCallback(ref);
    } catch {
      // A host refresh callback must not turn a confirmed write into a failure.
    }
  }

  private fireRoleSucceeded(ref: RepositoryItemRef): void {
    try {
      this.roleSucceededCallback(ref);
    } catch {
      // A host refresh callback must not turn a confirmed write into a failure.
    }
  }

  private setApprovalFailure(error: ApiError): void {
    this.approvalError = error;
    this.approvalErrorMessage = error.toUserMessage();
    this.approvalMessage = this.approvalErrorMessage;
    this.approvalReadbackConfirmed = false;
  }

  private setMergeFailure(error: ApiError): void {
    this.mergeError = error;
    this.mergeErrorMessage = error.toUserMessage();
    this.mergeMessage = this.mergeErrorMessage;
    this.mergeReadbackConfirmed = false;
  }

  private setCloseFailure(error: ApiError): void {
    this.closeError = error;
    this.closeErrorMessage = error.toUserMessage();
    this.closeMessage = this.closeErrorMessage;
  }

  private replaceToken(previous: CancelToken | undefined): CancelToken {
    this.cancelToken(previous);
    return new CancelToken();
  }

  private cancelToken(token: CancelToken | undefined): void {
    if (token !== undefined) {
      token.cancel();
    }
  }

  private isDetailCurrent(revision: number, token: CancelToken): boolean {
    return this.detailRevision === revision && this.detailToken === token && !token.isCanceled();
  }

  private isCommentsCurrent(revision: number, token: CancelToken): boolean {
    return this.commentsRevision === revision && this.commentsToken === token && !token.isCanceled();
  }

  private isFilesCurrent(revision: number, token: CancelToken): boolean {
    return this.filesRevision === revision && this.filesToken === token && !token.isCanceled();
  }

  private isCommitsCurrent(revision: number, token: CancelToken): boolean {
    return this.commitsRevision === revision && this.commitsToken === token
      && !token.isCanceled();
  }

  private isCommentWriteCurrent(revision: number, token: CancelToken): boolean {
    return this.commentWriteRevision === revision && this.commentWriteToken === token
      && !token.isCanceled();
  }

  private isApprovalCurrent(revision: number, token: CancelToken): boolean {
    return this.approvalRevision === revision && this.approvalToken === token
      && !token.isCanceled();
  }

  private isMergeCurrent(revision: number, token: CancelToken): boolean {
    return this.mergeRevision === revision && this.mergeToken === token
      && !token.isCanceled();
  }

  private isCloseCurrent(revision: number, token: CancelToken): boolean {
    return this.closeRevision === revision && this.closeToken === token
      && !token.isCanceled();
  }
}

export class EmptyPullRequestDetailStore extends PullRequestDetailStore {
  constructor() {
    super(new EmptyPullRequestRepository());
  }
}

function sameRef(left: RepositoryItemRef, right: RepositoryItemRef): boolean {
  return left.owner === right.owner && left.repo === right.repo && left.number === right.number;
}

function sameSha(left: string, right: string): boolean {
  return left.trim().toLowerCase() === right.trim().toLowerCase();
}

function splitLogins(value: string): string[] {
  const seen: Set<string> = new Set<string>();
  const logins: string[] = [];
  for (const part of value.split(',')) {
    const trimmed = part.trim();
    if (trimmed.length > 0 && !seen.has(trimmed)) {
      seen.add(trimmed);
      logins.push(trimmed);
    }
  }
  return logins;
}

function commentIds(items: CollaborationComment[]): Set<string> {
  const ids: Set<string> = new Set<string>();
  for (const item of items) {
    ids.add(item.id);
  }
  return ids;
}

function mergeComments(previous: CollaborationComment[],
  incoming: CollaborationComment[]): CollaborationComment[] {
  const result: CollaborationComment[] = [];
  const seen: Set<string> = new Set<string>();
  for (const comment of previous.concat(incoming)) {
    if (comment.id.length === 0 || seen.has(comment.id)) {
      continue;
    }
    seen.add(comment.id);
    result.push(comment);
  }
  return result;
}

function asApiError(err: ESObject): ApiError {
  if (err instanceof ApiError) {
    return err;
  }
  const message = err instanceof Error ? err.message : 'request failed';
  return new ApiError(ApiErrorKind.Unknown, 0, 0, message, '', '');
}


