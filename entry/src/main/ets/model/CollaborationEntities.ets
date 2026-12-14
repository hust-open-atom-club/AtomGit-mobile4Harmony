/** Stable app-facing identity for an Issue or pull request. */
export class RepositoryItemRef {
  readonly owner: string;
  readonly repo: string;
  readonly number: number;

  constructor(owner: string, repo: string, number: number) {
    this.owner = owner;
    this.repo = repo;
    this.number = number;
  }

  key(): string { return this.owner + '/' + this.repo + '#' + this.number; }
}

export enum RepositoryItemKind { Issue = 'issue', PullRequest = 'pull_request' }

export class ActivityItem {
  readonly id: string;
  readonly kind: string;
  readonly title: string;
  readonly actor: string;
  readonly repository: string;
  readonly createdAt: string;
  readonly target: RepositoryItemRef | undefined;
  /** Distinguishes an Issue target from a pull request target; undefined when unknown. */
  readonly targetKind: RepositoryItemKind | undefined;
  readonly actorAvatarUrl: string;
  readonly actionName: string;
  readonly webUrl: string;

  constructor(id: string, kind: string, title: string, actor: string, repository: string,
    createdAt: string, target?: RepositoryItemRef, targetKind?: RepositoryItemKind,
    actorAvatarUrl: string = '', actionName: string = '', webUrl: string = '') {
    this.id = id;
    this.kind = kind;
    this.title = title;
    this.actor = actor;
    this.repository = repository;
    this.createdAt = createdAt;
    this.target = target;
    this.targetKind = targetKind;
    this.actorAvatarUrl = actorAvatarUrl;
    this.actionName = actionName;
    this.webUrl = webUrl;
  }
}

/** Issue detail; the body and author are required by the processing page. */
export class IssueDetail {
  readonly ref: RepositoryItemRef;
  readonly title: string;
  readonly body: string;
  readonly state: string;
  readonly htmlUrl: string;
  readonly createdAt: string;
  readonly updatedAt: string;
  readonly author: string;
  readonly labels: string[];

  constructor(ref: RepositoryItemRef, title: string, body: string, state: string,
    htmlUrl: string, createdAt: string, updatedAt: string, author: string,
    labels: string[] = []) {
    this.ref = ref;
    this.title = title;
    this.body = body;
    this.state = state;
    this.htmlUrl = htmlUrl;
    this.createdAt = createdAt;
    this.updatedAt = updatedAt;
    this.author = author;
    this.labels = labels;
  }
}

export class ApprovalReviewer {
  readonly login: string;
  readonly name: string;
  readonly acceptStatus: string;

  constructor(login: string, name: string, acceptStatus: string) {
    this.login = login;
    this.name = name;
    this.acceptStatus = acceptStatus;
  }
}

/** Assignee/approver read model; acceptance is display-only in P0. */
export class PullRequestApprover {
  readonly login: string;
  readonly name: string;
  readonly acceptStatus: string;
  readonly isAssignee: boolean;
  readonly codeOwner: boolean;

  constructor(login: string, name: string, acceptStatus: string,
    isAssignee: boolean = false, codeOwner: boolean = false) {
    this.login = login;
    this.name = name;
    this.acceptStatus = acceptStatus;
    this.isAssignee = isAssignee;
    this.codeOwner = codeOwner;
  }
}

/** Three-state gate so a missing server field is never treated as a pass. */
export enum MergeGateStatus {
  Passed = 'passed',
  Failed = 'failed',
  NotReported = 'not_reported'
}

/** Server merge gates for the authenticated viewer. */
export class PullRequestMergeState {
  readonly reported: boolean;
  readonly overall: MergeGateStatus;
  readonly mergedByUser: MergeGateStatus;
  readonly statusWithoutUserAuth: MergeGateStatus;
  readonly conflict: MergeGateStatus;
  readonly branchMissing: MergeGateStatus;
  readonly workInProgress: MergeGateStatus;
  readonly resolveDiscussion: MergeGateStatus;
  readonly ciState: MergeGateStatus;
  readonly approvals: MergeGateStatus;
  readonly mergeBySelf: MergeGateStatus;
  readonly nonFastForward: MergeGateStatus;
  readonly canForceMerge: boolean;
  readonly serverReason: string;

  constructor(reported: boolean = false,
    overall: MergeGateStatus = MergeGateStatus.NotReported,
    mergedByUser: MergeGateStatus = MergeGateStatus.NotReported,
    statusWithoutUserAuth: MergeGateStatus = MergeGateStatus.NotReported,
    conflict: MergeGateStatus = MergeGateStatus.NotReported,
    branchMissing: MergeGateStatus = MergeGateStatus.NotReported,
    workInProgress: MergeGateStatus = MergeGateStatus.NotReported,
    resolveDiscussion: MergeGateStatus = MergeGateStatus.NotReported,
    ciState: MergeGateStatus = MergeGateStatus.NotReported,
    approvals: MergeGateStatus = MergeGateStatus.NotReported,
    mergeBySelf: MergeGateStatus = MergeGateStatus.NotReported,
    nonFastForward: MergeGateStatus = MergeGateStatus.NotReported,
    canForceMerge: boolean = false,
    serverReason: string = '') {
    this.reported = reported;
    this.overall = overall;
    this.mergedByUser = mergedByUser;
    this.statusWithoutUserAuth = statusWithoutUserAuth;
    this.conflict = conflict;
    this.branchMissing = branchMissing;
    this.workInProgress = workInProgress;
    this.resolveDiscussion = resolveDiscussion;
    this.ciState = ciState;
    this.approvals = approvals;
    this.mergeBySelf = mergeBySelf;
    this.nonFastForward = nonFastForward;
    this.canForceMerge = canForceMerge;
    this.serverReason = serverReason;
  }

  static notReported(): PullRequestMergeState {
    return new PullRequestMergeState();
  }

  static allPassed(canForceMerge: boolean = false): PullRequestMergeState {
    return new PullRequestMergeState(true, MergeGateStatus.Passed, MergeGateStatus.Passed,
      MergeGateStatus.Passed, MergeGateStatus.Passed, MergeGateStatus.Passed,
      MergeGateStatus.Passed, MergeGateStatus.Passed, MergeGateStatus.Passed,
      MergeGateStatus.Passed, MergeGateStatus.Passed, MergeGateStatus.Passed,
      canForceMerge, '');
  }
}

/** Pull request detail; carries the head SHA and approval readback fields. */
export class PullRequestDetail {
  readonly ref: RepositoryItemRef;
  readonly title: string;
  readonly body: string;
  readonly state: string;
  readonly merged: boolean;
  readonly mergedAt: string;
  readonly mergeable: boolean;
  readonly headSha: string;
  readonly baseSha: string;
  readonly htmlUrl: string;
  readonly updatedAt: string;
  readonly author: string;
  readonly approvalReviewers: ApprovalReviewer[];
  readonly draft: boolean;
  readonly mergeCheck: MergeGateStatus;
  readonly mergeState: PullRequestMergeState;
  readonly headRef: string;
  readonly baseRef: string;
  readonly assignees: PullRequestApprover[];
  readonly mergeMethod: string;
  readonly commentCount: number;
  readonly testers: string[];

  constructor(ref: RepositoryItemRef, title: string, body: string, state: string,
    merged: boolean, mergedAt: string, mergeable: boolean, headSha: string, baseSha: string,
    htmlUrl: string, updatedAt: string, author: string,
    approvalReviewers: ApprovalReviewer[] = [], draft: boolean = false,
    mergeCheck: MergeGateStatus = MergeGateStatus.NotReported,
    mergeState: PullRequestMergeState = PullRequestMergeState.notReported(),
    headRef: string = '', baseRef: string = '',
    assignees: PullRequestApprover[] = [], mergeMethod: string = '',
    commentCount: number = 0, testers: string[] = []) {
    this.ref = ref;
    this.title = title;
    this.body = body;
    this.state = state;
    this.merged = merged;
    this.mergedAt = mergedAt;
    this.mergeable = mergeable;
    this.headSha = headSha;
    this.baseSha = baseSha;
    this.htmlUrl = htmlUrl;
    this.updatedAt = updatedAt;
    this.author = author;
    this.approvalReviewers = approvalReviewers;
    this.draft = draft;
    this.mergeCheck = mergeCheck;
    this.mergeState = mergeState;
    this.headRef = headRef;
    this.baseRef = baseRef;
    this.assignees = assignees;
    this.mergeMethod = mergeMethod;
    this.commentCount = commentCount;
    this.testers = testers;
  }

  withCommentCount(value: number): PullRequestDetail {
    return new PullRequestDetail(this.ref, this.title, this.body, this.state, this.merged,
      this.mergedAt, this.mergeable, this.headSha, this.baseSha, this.htmlUrl, this.updatedAt,
      this.author, this.approvalReviewers, this.draft, this.mergeCheck, this.mergeState,
      this.headRef, this.baseRef, this.assignees, this.mergeMethod, value, this.testers);
  }
}

/** One commit in a pull request; `message` keeps the raw commit message. */
export class PullRequestCommit {
  readonly sha: string;
  readonly message: string;
  readonly authorLogin: string;
  readonly authorName: string;
  readonly committedAt: string;
  readonly htmlUrl: string;

  constructor(sha: string, message: string, authorLogin: string, authorName: string,
    committedAt: string, htmlUrl: string) {
    this.sha = sha;
    this.message = message;
    this.authorLogin = authorLogin;
    this.authorName = authorName;
    this.committedAt = committedAt;
    this.htmlUrl = htmlUrl;
  }
}

export class NotificationItem {
  readonly id: string;
  readonly repository: string;
  readonly subjectType: string;
  readonly title: string;
  readonly unread: boolean;
  readonly updatedAt: string;
  readonly target: RepositoryItemRef | undefined;
  readonly targetKind: RepositoryItemKind | undefined;

  constructor(id: string, repository: string, subjectType: string, title: string,
    unread: boolean, updatedAt: string, target?: RepositoryItemRef,
    targetKind?: RepositoryItemKind) {
    this.id = id;
    this.repository = repository;
    this.subjectType = subjectType;
    this.title = title;
    this.unread = unread;
    this.updatedAt = updatedAt;
    this.target = target;
    this.targetKind = targetKind;
  }
}

export class CollaborationComment {
  readonly id: string;
  readonly body: string;
  readonly author: string;
  readonly htmlUrl: string;
  readonly createdAt: string;
  readonly commentType: string;
  readonly discussionId: string;
  readonly parentId: string;
  readonly resolved: boolean;

  constructor(id: string, body: string, author: string, htmlUrl: string, createdAt: string,
    commentType: string = '', discussionId: string = '', parentId: string = '',
    resolved: boolean = false) {
    this.id = id;
    this.body = body;
    this.author = author;
    this.htmlUrl = htmlUrl;
    this.createdAt = createdAt;
    this.commentType = commentType;
    this.discussionId = discussionId;
    this.parentId = parentId;
    this.resolved = resolved;
  }
}

/**
 * Changed file of a pull request. `patch` is absent for binary, too-large, or
 * truncated files; `truncated` marks a patch the client clipped to its cap.
 */
export class PullRequestFile {
  readonly path: string;
  readonly status: string;
  readonly additions: number;
  readonly deletions: number;
  readonly patch: string | undefined;
  readonly oldPath: string;
  readonly tooLarge: boolean;
  readonly truncated: boolean;
  readonly sha: string;

  constructor(path: string, status: string, additions: number, deletions: number,
    patch?: string, oldPath: string = '', tooLarge: boolean = false,
    truncated: boolean = false, sha: string = '') {
    this.path = path;
    this.status = status;
    this.additions = additions;
    this.deletions = deletions;
    this.patch = patch;
    this.oldPath = oldPath;
    this.tooLarge = tooLarge;
    this.truncated = truncated;
    this.sha = sha;
  }
}
