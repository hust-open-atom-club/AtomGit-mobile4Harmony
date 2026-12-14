import {
  ApprovalReviewer,
  MergeGateStatus,
  PullRequestApprover,
  PullRequestDetail
} from './CollaborationEntities';
import { ReviewDecision, reviewDecision } from './ReviewDecision';

/** Viewer role derived only from approval_reviewers and the author field. */
export enum ViewerReviewRole {
  Author = 'author',
  Pending = 'pending',
  Approved = 'approved',
  Rejected = 'rejected',
  NotReviewer = 'not_reviewer',
  Unknown = 'unknown'
}

/** Read-only acceptance derived from assignees; never grants Approve. */
export enum ApproverAcceptance {
  Pending = 'pending',
  Accepted = 'accepted',
  Rejected = 'rejected',
  NotApprover = 'not_approver',
  Author = 'author',
  Unknown = 'unknown'
}

export enum ActionLock {
  None = 'none',
  InFlight = 'in_flight',
  Unconfirmed = 'unconfirmed',
  Unknown = 'unknown'
}

export enum PullRequestBlock {
  None = 'none',
  AlreadyMerged = 'already_merged',
  NotOpen = 'not_open',
  Draft = 'draft',
  Conflicts = 'conflicts',
  ViewerUnknown = 'viewer_unknown',
  ViewerIsAuthor = 'viewer_is_author',
  NotApprover = 'not_approver',
  ApproverAccepted = 'approver_accepted',
  ApproverRejected = 'approver_rejected',
  ApproverUnknown = 'approver_unknown',
  HeadNotReviewed = 'head_not_reviewed',
  ActionInFlight = 'action_in_flight',
  ActionUnconfirmed = 'action_unconfirmed',
  ActionUnknown = 'action_unknown',
  MergeStateNotReported = 'merge_state_not_reported',
  MergeCheckNotReported = 'merge_check_not_reported',
  MergeCheckFailed = 'merge_check_failed',
  MergePermissionNotReported = 'merge_permission_not_reported',
  MergePermissionDenied = 'merge_permission_denied',
  MergeGateNotReported = 'merge_gate_not_reported',
  MergeGateFailed = 'merge_gate_failed',
  ClosePermissionNotReported = 'close_permission_not_reported',
  ClosePermissionDenied = 'close_permission_denied'
}

export class ActionEligibility {
  readonly allowed: boolean;
  readonly block: PullRequestBlock;
  readonly serverReason: string;

  constructor(allowed: boolean = false, block: PullRequestBlock = PullRequestBlock.None,
    serverReason: string = '') {
    this.allowed = allowed;
    this.block = block;
    this.serverReason = serverReason;
  }
}

export function isApprovalAccepted(status: string): boolean {
  return reviewDecision(status) === ReviewDecision.Approved;
}

export function isApprovalRejected(status: string): boolean {
  return reviewDecision(status) === ReviewDecision.Rejected;
}

/** Single merged predicate shared by repository, store, and UI. */
export function isPullRequestMerged(detail: PullRequestDetail): boolean {
  return detail.merged || detail.state.trim().toLowerCase() === 'merged'
    || detail.mergedAt.trim().length > 0;
}

export function viewerReviewRole(detail: PullRequestDetail, login: string): ViewerReviewRole {
  const normalized = login.trim().toLowerCase();
  if (normalized.length === 0) {
    return ViewerReviewRole.Unknown;
  }
  const author = detail.author.trim().toLowerCase();
  if (author.length > 0 && author === normalized) {
    return ViewerReviewRole.Author;
  }
  let match: ApprovalReviewer | undefined = undefined;
  for (const reviewer of detail.approvalReviewers) {
    if (reviewer.login.trim().toLowerCase() === normalized) {
      match = reviewer;
      break;
    }
  }
  if (match === undefined) {
    return ViewerReviewRole.NotReviewer;
  }
  switch (reviewDecision(match.acceptStatus)) {
    case ReviewDecision.Approved:
      return ViewerReviewRole.Approved;
    case ReviewDecision.Rejected:
      return ViewerReviewRole.Rejected;
    case ReviewDecision.Pending:
      return ViewerReviewRole.Pending;
    default:
      return ViewerReviewRole.Unknown;
  }
}

export function approverAcceptance(detail: PullRequestDetail, login: string):
  ApproverAcceptance {
  const normalized = login.trim().toLowerCase();
  if (normalized.length === 0) {
    return ApproverAcceptance.Unknown;
  }
  const author = detail.author.trim().toLowerCase();
  if (author.length > 0 && author === normalized) {
    return ApproverAcceptance.Author;
  }
  let match: PullRequestApprover | undefined = undefined;
  for (const approver of detail.assignees) {
    if (approver.login.trim().toLowerCase() === normalized) {
      match = approver;
      break;
    }
  }
  if (match === undefined) {
    return ApproverAcceptance.NotApprover;
  }
  switch (reviewDecision(match.acceptStatus)) {
    case ReviewDecision.Approved:
      return ApproverAcceptance.Accepted;
    case ReviewDecision.Rejected:
      return ApproverAcceptance.Rejected;
    case ReviewDecision.Pending:
      return ApproverAcceptance.Pending;
    default:
      return ApproverAcceptance.Unknown;
  }
}

export function evaluateApprove(detail: PullRequestDetail, login: string,
  reviewedHeadSha: string, lock: ActionLock): ActionEligibility {
  if (isPullRequestMerged(detail)) {
    return new ActionEligibility(false, PullRequestBlock.AlreadyMerged);
  }
  if (lock === ActionLock.InFlight) {
    return new ActionEligibility(false, PullRequestBlock.ActionInFlight);
  }
  if (lock === ActionLock.Unconfirmed) {
    return new ActionEligibility(false, PullRequestBlock.ActionUnconfirmed);
  }
  if (lock === ActionLock.Unknown) {
    return new ActionEligibility(false, PullRequestBlock.ActionUnknown);
  }
  if (detail.state.trim().toLowerCase() !== 'open') {
    return new ActionEligibility(false, PullRequestBlock.NotOpen);
  }
  if (login.trim().length === 0) {
    return new ActionEligibility(false, PullRequestBlock.ViewerUnknown);
  }
  const author = detail.author.trim().toLowerCase();
  if (author.length > 0 && author === login.trim().toLowerCase()) {
    return new ActionEligibility(false, PullRequestBlock.ViewerIsAuthor);
  }
  switch (approverAcceptance(detail, login)) {
    case ApproverAcceptance.NotApprover:
      return new ActionEligibility(false, PullRequestBlock.NotApprover);
    case ApproverAcceptance.Accepted:
      return new ActionEligibility(false, PullRequestBlock.ApproverAccepted);
    case ApproverAcceptance.Rejected:
      return new ActionEligibility(false, PullRequestBlock.ApproverRejected);
    case ApproverAcceptance.Unknown:
      return new ActionEligibility(false, PullRequestBlock.ApproverUnknown);
    case ApproverAcceptance.Author:
      return new ActionEligibility(false, PullRequestBlock.ViewerIsAuthor);
    default:
      break;
  }
  if (reviewedHeadSha.trim().length === 0
    || reviewedHeadSha.trim().toLowerCase() !== detail.headSha.trim().toLowerCase()) {
    return new ActionEligibility(false, PullRequestBlock.HeadNotReviewed);
  }
  return new ActionEligibility(true, PullRequestBlock.None);
}

export function evaluateMerge(detail: PullRequestDetail,
  lock: ActionLock): ActionEligibility {
  if (isPullRequestMerged(detail)) {
    return new ActionEligibility(false, PullRequestBlock.AlreadyMerged);
  }
  if (lock === ActionLock.InFlight) {
    return new ActionEligibility(false, PullRequestBlock.ActionInFlight);
  }
  if (lock === ActionLock.Unconfirmed) {
    return new ActionEligibility(false, PullRequestBlock.ActionUnconfirmed);
  }
  if (lock === ActionLock.Unknown) {
    return new ActionEligibility(false, PullRequestBlock.ActionUnknown);
  }
  if (detail.state.trim().toLowerCase() !== 'open') {
    return new ActionEligibility(false, PullRequestBlock.NotOpen);
  }
  if (detail.draft) {
    return new ActionEligibility(false, PullRequestBlock.Draft);
  }
  if (!detail.mergeable) {
    return new ActionEligibility(false, PullRequestBlock.Conflicts);
  }
  if (!detail.mergeState.reported) {
    return new ActionEligibility(false, PullRequestBlock.MergeStateNotReported);
  }
  if (detail.mergeCheck === MergeGateStatus.Failed) {
    return new ActionEligibility(false, PullRequestBlock.MergeCheckFailed,
      detail.mergeState.serverReason);
  }
  if (detail.mergeCheck !== MergeGateStatus.Passed) {
    return new ActionEligibility(false, PullRequestBlock.MergeCheckNotReported);
  }
  if (detail.mergeState.mergedByUser === MergeGateStatus.Failed) {
    return new ActionEligibility(false, PullRequestBlock.MergePermissionDenied,
      detail.mergeState.serverReason);
  }
  if (detail.mergeState.mergedByUser !== MergeGateStatus.Passed) {
    return new ActionEligibility(false, PullRequestBlock.MergePermissionNotReported);
  }
  if (detail.mergeState.overall === MergeGateStatus.Failed) {
    return new ActionEligibility(false, PullRequestBlock.MergeGateFailed,
      detail.mergeState.serverReason);
  }
  if (detail.mergeState.overall !== MergeGateStatus.Passed) {
    return new ActionEligibility(false, PullRequestBlock.MergeGateNotReported);
  }
  return new ActionEligibility(true, PullRequestBlock.None);
}

/**
 * Closing is allowed for the author and for viewers with the server-reported
 * push (merge permission) gate. No dedicated close-permission field exists, so
 * `merged_by_user_passed` is the only server signal for non-authors, and a
 * missing report fails closed.
 */
export function evaluateClose(detail: PullRequestDetail, login: string,
  lock: ActionLock): ActionEligibility {
  if (isPullRequestMerged(detail)) {
    return new ActionEligibility(false, PullRequestBlock.AlreadyMerged);
  }
  if (lock === ActionLock.InFlight) {
    return new ActionEligibility(false, PullRequestBlock.ActionInFlight);
  }
  if (lock === ActionLock.Unconfirmed) {
    return new ActionEligibility(false, PullRequestBlock.ActionUnconfirmed);
  }
  if (lock === ActionLock.Unknown) {
    return new ActionEligibility(false, PullRequestBlock.ActionUnknown);
  }
  if (detail.state.trim().toLowerCase() !== 'open') {
    return new ActionEligibility(false, PullRequestBlock.NotOpen);
  }
  if (login.trim().length === 0) {
    return new ActionEligibility(false, PullRequestBlock.ViewerUnknown);
  }
  const author = detail.author.trim().toLowerCase();
  if (author.length > 0 && author === login.trim().toLowerCase()) {
    return new ActionEligibility(true, PullRequestBlock.None);
  }
  if (detail.mergeState.mergedByUser === MergeGateStatus.Failed) {
    return new ActionEligibility(false, PullRequestBlock.ClosePermissionDenied);
  }
  if (detail.mergeState.mergedByUser !== MergeGateStatus.Passed) {
    return new ActionEligibility(false, PullRequestBlock.ClosePermissionNotReported);
  }
  return new ActionEligibility(true, PullRequestBlock.None);
}

export function approveBlockedText(eligibility: ActionEligibility): string {
  switch (eligibility.block) {
    case PullRequestBlock.AlreadyMerged:
      return '该 Pull Request 已合并。';
    case PullRequestBlock.NotOpen:
      return '只有开启中的 Pull Request 才能 Approve。';
    case PullRequestBlock.ViewerUnknown:
      return '请重新登录后再 Approve。';
    case PullRequestBlock.ViewerIsAuthor:
      return '你是该 Pull Request 的作者。';
    case PullRequestBlock.NotApprover:
      return '你不是被指派的 Approver。';
    case PullRequestBlock.ApproverAccepted:
      return '你已接受 Approve。';
    case PullRequestBlock.ApproverRejected:
      return '你已拒绝 Approve。';
    case PullRequestBlock.ApproverUnknown:
      return '无法识别你的 Approve 状态。';
    case PullRequestBlock.HeadNotReviewed:
      return '请先 Review 最新 head 再接受 Approve。';
    case PullRequestBlock.ActionInFlight:
      return 'Approve 请求进行中。';
    case PullRequestBlock.ActionUnconfirmed:
      return 'Approve 已提交但尚未确认，请检查状态。';
    case PullRequestBlock.ActionUnknown:
      return 'Approve 结果未知，请检查状态。';
    default:
      return '';
  }
}

export function mergeBlockedText(eligibility: ActionEligibility): string {
  switch (eligibility.block) {
    case PullRequestBlock.AlreadyMerged:
      return '该 Pull Request 已合并。';
    case PullRequestBlock.NotOpen:
      return '只有开启中的 Pull Request 才能 Merge。';
    case PullRequestBlock.Draft:
      return '草稿 Pull Request 不能 Merge。';
    case PullRequestBlock.Conflicts:
      return '请先解决 Merge 冲突再 Merge。';
    case PullRequestBlock.MergeStateNotReported:
      return '服务端未报告该 Pull Request 的 Merge 资格。';
    case PullRequestBlock.MergeCheckNotReported:
      return '服务端未报告 Merge 检查是否通过。';
    case PullRequestBlock.MergeCheckFailed:
      return 'Merge 检查尚未通过。';
    case PullRequestBlock.MergePermissionNotReported:
      return '服务端未报告你的 Merge 权限。';
    case PullRequestBlock.MergePermissionDenied:
      return '你没有 Merge 该 Pull Request 的权限。';
    case PullRequestBlock.MergeGateNotReported:
      return '服务端未报告总体 Merge 门禁。';
    case PullRequestBlock.MergeGateFailed:
      return '该 Pull Request 当前不可 Merge。';
    case PullRequestBlock.ActionInFlight:
      return 'Merge 请求进行中。';
    case PullRequestBlock.ActionUnconfirmed:
      return 'Merge 已提交但尚未确认，请检查状态。';
    case PullRequestBlock.ActionUnknown:
      return 'Merge 结果未知，请检查状态。';
    default:
      return '';
  }
}

export function closeBlockedText(eligibility: ActionEligibility): string {
  switch (eligibility.block) {
    case PullRequestBlock.AlreadyMerged:
      return '该 Pull Request 已合并。';
    case PullRequestBlock.NotOpen:
      return '该 Pull Request 已关闭。';
    case PullRequestBlock.ViewerUnknown:
      return '请重新登录后再关闭。';
    case PullRequestBlock.ClosePermissionDenied:
      return '仅作者或仓库成员可关闭。';
    case PullRequestBlock.ClosePermissionNotReported:
      return '服务端未报告你的仓库写权限。';
    case PullRequestBlock.ActionInFlight:
      return '操作进行中。';
    case PullRequestBlock.ActionUnconfirmed:
    case PullRequestBlock.ActionUnknown:
      return '关闭结果未确认，请检查状态。';
    default:
      return '';
  }
}

export function reviewRoleLabel(role: ViewerReviewRole): string {
  switch (role) {
    case ViewerReviewRole.Author:
      return '作者';
    case ViewerReviewRole.Pending:
      return '待 Review';
    case ViewerReviewRole.Approved:
      return 'Review 已通过';
    case ViewerReviewRole.Rejected:
      return 'Review 未通过';
    case ViewerReviewRole.NotReviewer:
      return '未被要求 Review';
    default:
      return '未知';
  }
}

export function approverRoleLabel(role: ApproverAcceptance): string {
  switch (role) {
    case ApproverAcceptance.Pending:
      return '待 Approve';
    case ApproverAcceptance.Accepted:
      return '已接受 Approve';
    case ApproverAcceptance.Rejected:
      return '已拒绝 Approve';
    case ApproverAcceptance.NotApprover:
      return '不是 Approver';
    case ApproverAcceptance.Author:
      return '作者';
    default:
      return '未知';
  }
}

export function mergeGateLabel(status: MergeGateStatus): string {
  switch (status) {
    case MergeGateStatus.Passed:
      return '已通过';
    case MergeGateStatus.Failed:
      return '未通过';
    default:
      return '未报告';
  }
}
