import { CancellationSignal } from '../common/Cancellation';
import { OffsetPageRequest, Page, PageRequest } from '../common/Pager';
import { CheckRun, CurrentUser, NamespaceItem, OrgSummary, RepoEntry, RepoFileContent, RepoSummary }
  from '../model/Entities';
import {
  ActivityItem,
  CollaborationComment,
  IssueDetail,
  NotificationItem,
  PullRequestCommit,
  PullRequestDetail,
  PullRequestFile,
  RepositoryItemRef
} from '../model/CollaborationEntities';
import { TodoListItem } from '../model/TodoWorkbench';
import {
  CollaborationRole,
  PullRequestPolicy,
  PullRequestPolicyUpdate
} from '../model/PullRequestSettings';

export interface UserRepository {
  currentUser(cancel?: CancellationSignal): Promise<CurrentUser>;
}

export interface MineRepository {
  myRepos(request: OffsetPageRequest, cancel?: CancellationSignal): Promise<Page<RepoSummary>>;
  myNamespaces(cancel?: CancellationSignal): Promise<NamespaceItem[]>;
  orgsOf(username: string, cancel?: CancellationSignal): Promise<OrgSummary[]>;
}

export interface RepoReadRepository {
  repoDetail(owner: string, repo: string, cancel?: CancellationSignal): Promise<RepoSummary>;
  listDir(owner: string, repo: string, path: string, cancel?: CancellationSignal): Promise<RepoEntry[]>;
  fileContent(owner: string, repo: string, path: string, cancel?: CancellationSignal): Promise<RepoFileContent>;
  checkRuns(owner: string, repo: string, branch: string | undefined, request: OffsetPageRequest,
    cancel?: CancellationSignal):
    Promise<Page<CheckRun>>;
}

export enum PullRequestTodoScope {
  NeedsApproval = 'need_my_approve',
  NeedsReview = 'need_my_review',
  AssignedToMe = 'assigned_to_me',
  CreatedByMe = 'created_by_me'
}

/** Client caps applied while loading pull request files. */
export const DEFAULT_MAX_PR_FILES: number = 100;
export const DEFAULT_MAX_PATCH_CHARS: number = 200000;
export const DEFAULT_MAX_PR_COMMITS: number = 100;

export class PullRequestFilesOptions {
  readonly maxFiles: number;
  readonly maxPatchChars: number;

  constructor(maxFiles: number = DEFAULT_MAX_PR_FILES,
    maxPatchChars: number = DEFAULT_MAX_PATCH_CHARS) {
    this.maxFiles = Number.isFinite(maxFiles) && maxFiles >= 1
      ? Math.floor(maxFiles) : DEFAULT_MAX_PR_FILES;
    this.maxPatchChars = Number.isFinite(maxPatchChars) && maxPatchChars >= 1
      ? Math.floor(maxPatchChars) : DEFAULT_MAX_PATCH_CHARS;
  }
}

export class PullRequestCommitsOptions {
  readonly maxCommits: number;

  constructor(maxCommits: number = DEFAULT_MAX_PR_COMMITS) {
    this.maxCommits = Number.isFinite(maxCommits) && maxCommits >= 1
      ? Math.floor(maxCommits) : DEFAULT_MAX_PR_COMMITS;
  }
}

/**
 * Formal approval options. An empty `expectedHeadSha` skips the check; otherwise
 * the adapter must reject the request when the current head SHA differs, so the
 * user cannot approve a version they did not review.
 */
export class ApprovePullRequestOptions {
  readonly force: boolean;
  readonly expectedHeadSha: string;

  constructor(force: boolean = false, expectedHeadSha: string = '') {
    this.force = force;
    this.expectedHeadSha = expectedHeadSha;
  }
}

/** Merge options. Expected head prevents merging a version that changed after review. */
export class MergePullRequestOptions {
  readonly expectedHeadSha: string;
  readonly mergeMethod: string;
  readonly forceMerge: boolean;
  readonly squash: boolean;

  constructor(expectedHeadSha: string = '', mergeMethod: string = '',
    forceMerge: boolean = false, squash: boolean = false) {
    this.expectedHeadSha = expectedHeadSha.trim();
    // Empty means "use the repository default"; the adapter omits merge_method.
    this.mergeMethod = mergeMethod.trim();
    this.forceMerge = forceMerge;
    this.squash = squash;
  }
}

export interface ActivityRepository {
  personalActivity(username: string, year: number, request: PageRequest,
    cancel?: CancellationSignal): Promise<Page<ActivityItem>>;
  repositoryActivity(owner: string, repo: string, request: PageRequest,
    cancel?: CancellationSignal): Promise<Page<ActivityItem>>;
}

/** Todo relation reads used by the two GitHub-style worklists. */
export interface TodoWorkbenchRepository {
  assignedIssueItems(request: PageRequest, cancel?: CancellationSignal): Promise<Page<TodoListItem>>;
  createdIssueItems(request: PageRequest, cancel?: CancellationSignal): Promise<Page<TodoListItem>>;
  pullRequestItems(scope: PullRequestTodoScope, request: PageRequest,
    cancel?: CancellationSignal): Promise<Page<TodoListItem>>;
  repositoryIssueItems(owner: string, repo: string, request: PageRequest,
    cancel?: CancellationSignal): Promise<Page<TodoListItem>>;
  repositoryPullRequestItems(owner: string, repo: string, request: PageRequest,
    cancel?: CancellationSignal): Promise<Page<TodoListItem>>;
}

export interface IssueRepository {
  issue(ref: RepositoryItemRef, cancel?: CancellationSignal): Promise<IssueDetail>;
  issueComments(ref: RepositoryItemRef, request: PageRequest, cancel?: CancellationSignal): Promise<Page<CollaborationComment>>;
  addIssueComment(ref: RepositoryItemRef, body: string, cancel?: CancellationSignal): Promise<string>;
}

export interface PullRequestRepository {
  pullRequest(ref: RepositoryItemRef, cancel?: CancellationSignal): Promise<PullRequestDetail>;
  /** `commentType` filters plain comments from review/diff comments when the endpoint supports it. */
  pullRequestComments(ref: RepositoryItemRef, request: PageRequest, commentType?: string,
    cancel?: CancellationSignal): Promise<Page<CollaborationComment>>;
  pullRequestFiles(ref: RepositoryItemRef, options?: PullRequestFilesOptions,
    cancel?: CancellationSignal): Promise<PullRequestFile[]>;
  pullRequestCommits(ref: RepositoryItemRef, options?: PullRequestCommitsOptions,
    cancel?: CancellationSignal): Promise<PullRequestCommit[]>;
  addPullRequestComment(ref: RepositoryItemRef, body: string,
    cancel?: CancellationSignal): Promise<void>;
  /** The caller is expected to read the PR detail back before showing success. */
  approvePullRequest(ref: RepositoryItemRef, options?: ApprovePullRequestOptions,
    cancel?: CancellationSignal): Promise<PullRequestDetail>;
  /** Server-enforced merge permission; resolves with reread detail only after confirmation. */
  mergePullRequest(ref: RepositoryItemRef, options?: MergePullRequestOptions,
    cancel?: CancellationSignal): Promise<PullRequestDetail>;
  /** Closes an open pull request; resolves with reread detail only after confirmation. */
  closePullRequest(ref: RepositoryItemRef, cancel?: CancellationSignal): Promise<PullRequestDetail>;
  addPullRequestRole(ref: RepositoryItemRef, role: CollaborationRole, logins: string[],
    cancel?: CancellationSignal): Promise<void>;
  removePullRequestRole(ref: RepositoryItemRef, role: CollaborationRole, logins: string[],
    cancel?: CancellationSignal): Promise<void>;
  /** Replaces the configured merger list; the server does not echo it back on reads. */
  setPullRequestMergers(ref: RepositoryItemRef, logins: string[],
    cancel?: CancellationSignal): Promise<void>;
  pullRequestPolicy(owner: string, repo: string,
    cancel?: CancellationSignal): Promise<PullRequestPolicy>;
  updatePullRequestPolicy(owner: string, repo: string, update: PullRequestPolicyUpdate,
    cancel?: CancellationSignal): Promise<PullRequestPolicy>;
}

export interface NotificationRepository {
  notifications(owner: string, repo: string, request: PageRequest, unreadOnly: boolean,
    cancel?: CancellationSignal): Promise<Page<NotificationItem>>;
  markNotificationsRead(owner: string, repo: string, ids: string[], cancel?: CancellationSignal): Promise<void>;
}

export interface SessionReadRepository extends UserRepository, MineRepository {
}
