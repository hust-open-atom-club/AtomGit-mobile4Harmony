import { describe, it, expect } from '@ohos/hypium';

import { ApiError, ApiErrorKind } from '../main/ets/common/ApiError';
import { CancellationSignal } from '../main/ets/common/Cancellation';
import { OffsetPageRequest, Page, PageRequest } from '../main/ets/common/Pager';
import {
  ApprovalReviewer,
  CollaborationComment,
  MergeGateStatus,
  PullRequestCommit,
  PullRequestDetail,
  PullRequestApprover,
  PullRequestFile,
  PullRequestMergeState,
  RepositoryItemRef
} from '../main/ets/model/CollaborationEntities';
import {
  ApprovePullRequestOptions,
  MergePullRequestOptions,
  PullRequestCommitsOptions,
  PullRequestFilesOptions,
  PullRequestRepository
} from '../main/ets/repository/Ports';
import {
  CollaborationRole,
  PullRequestPolicy,
  PullRequestPolicyUpdate
} from '../main/ets/model/PullRequestSettings';
import {
  PR_HEAD_MISMATCH_MESSAGE,
  PR_MERGE_HEAD_MISMATCH_MESSAGE,
  PullRequestActionUnknownError,
  PullRequestHeadMismatchError,
  PullRequestMergeBlockedError,
  PullRequestMergeHeadMismatchError
} from '../main/ets/repository/PullRequestRepository';
import {
  ApprovalUiState,
  CloseUiState,
  MergeUiState,
  PullRequestDetailStore
} from '../main/ets/viewmodel/PullRequestDetailStore';

class DetailDeferred {
  readonly promise: Promise<PullRequestDetail>;
  private resolveFn: (value: PullRequestDetail) => void = () => {};

  constructor() {
    this.promise = new Promise<PullRequestDetail>((resolve) => {
      this.resolveFn = resolve;
    });
  }

  resolve(value: PullRequestDetail): void {
    this.resolveFn(value);
  }
}

class PolicyDeferred {
  readonly promise: Promise<PullRequestPolicy>;
  private resolveFn: (value: PullRequestPolicy) => void = () => {};

  constructor() {
    this.promise = new Promise<PullRequestPolicy>((resolve) => {
      this.resolveFn = resolve;
    });
  }

  resolve(value: PullRequestPolicy): void {
    this.resolveFn(value);
  }
}

class CommentPageDeferred {
  readonly promise: Promise<Page<CollaborationComment>>;
  private resolveFn: (value: Page<CollaborationComment>) => void = () => {};

  constructor() {
    this.promise = new Promise<Page<CollaborationComment>>((resolve) => {
      this.resolveFn = resolve;
    });
  }

  resolve(value: Page<CollaborationComment>): void {
    this.resolveFn(value);
  }
}

class VoidDeferred {
  readonly promise: Promise<void>;
  private resolveFn: () => void = () => {};

  constructor() {
    this.promise = new Promise<void>((resolve) => {
      this.resolveFn = resolve;
    });
  }

  resolve(): void {
    this.resolveFn();
  }
}

type DetailResponse = PullRequestDetail | ApiError | DetailDeferred;
type CommentResponse = Page<CollaborationComment> | ApiError | CommentPageDeferred;
type MergeResponse = PullRequestDetail | ApiError | DetailDeferred;

class FakePullRequestRepository implements PullRequestRepository {
  readonly detailResponses: DetailResponse[] = [];
  readonly detailSignals: Array<CancellationSignal | undefined> = [];
  readonly commentResponses: CommentResponse[] = [];
  readonly fileResponses: Array<PullRequestFile[] | ApiError> = [];
  readonly commitResponses: Array<PullRequestCommit[] | ApiError> = [];
  readonly mergeResponses: MergeResponse[] = [];
  readonly approveResponses: DetailResponse[] = [];
  readonly closeResponses: MergeResponse[] = [];
  readonly policyResponses: Array<PullRequestPolicy | ApiError | PolicyDeferred> = [];
  readonly commentRequests: PageRequest[] = [];
  readonly mergeOptions: Array<MergePullRequestOptions | undefined> = [];
  detailCalls: number = 0;
  commentCalls: number = 0;
  fileCalls: number = 0;
  commitCalls: number = 0;
  addCalls: number = 0;
  approveCalls: number = 0;
  mergeCalls: number = 0;
  closeCalls: number = 0;
  addError: ApiError | undefined = undefined;
  approveError: ApiError | undefined = undefined;
  mergeError: ApiError | undefined = undefined;
  closeError: ApiError | undefined = undefined;
  addDeferred: VoidDeferred | undefined = undefined;
  approveDeferred: VoidDeferred | undefined = undefined;
  roleDeferred: VoidDeferred | undefined = undefined;
  policyFailure: Error | undefined = undefined;

  async pullRequest(ref: RepositoryItemRef, cancel?: CancellationSignal): Promise<PullRequestDetail> {
    this.detailCalls++;
    this.detailSignals.push(cancel);
    const value = this.detailResponses.shift();
    if (value === undefined) {
      throw new ApiError(ApiErrorKind.Unknown, 0, 0, 'unexpected detail request', '', '');
    }
    if (value instanceof ApiError) {
      throw value;
    }
    if (value instanceof DetailDeferred) {
      return value.promise;
    }
    return value;
  }

  async pullRequestComments(ref: RepositoryItemRef, request: PageRequest, commentType?: string,
    cancel?: CancellationSignal): Promise<Page<CollaborationComment>> {
    this.commentCalls++;
    this.commentRequests.push(request);
    const value = this.commentResponses.shift();
    if (value === undefined) {
      return Page.empty<CollaborationComment>(request);
    }
    if (value instanceof ApiError) {
      throw value;
    }
    if (value instanceof CommentPageDeferred) {
      return value.promise;
    }
    return value;
  }

  async pullRequestFiles(ref: RepositoryItemRef, options?: PullRequestFilesOptions,
    cancel?: CancellationSignal): Promise<PullRequestFile[]> {
    this.fileCalls++;
    const value = this.fileResponses.shift();
    if (value === undefined) {
      return [];
    }
    if (value instanceof ApiError) {
      throw value;
    }
    return value;
  }

  async pullRequestCommits(ref: RepositoryItemRef, options?: PullRequestCommitsOptions,
    cancel?: CancellationSignal): Promise<PullRequestCommit[]> {
    this.commitCalls++;
    const value = this.commitResponses.shift();
    if (value === undefined) {
      return [];
    }
    if (value instanceof ApiError) {
      throw value;
    }
    return value;
  }

  async addPullRequestComment(ref: RepositoryItemRef, body: string,
    cancel?: CancellationSignal): Promise<void> {
    this.addCalls++;
    if (this.addError !== undefined) {
      throw this.addError;
    }
    if (this.addDeferred !== undefined) {
      await this.addDeferred.promise;
    }
  }

  async approvePullRequest(ref: RepositoryItemRef, options?: ApprovePullRequestOptions,
    cancel?: CancellationSignal): Promise<PullRequestDetail> {
    this.approveCalls++;
    if (this.approveError !== undefined) {
      throw this.approveError;
    }
    if (this.approveDeferred !== undefined) {
      await this.approveDeferred.promise;
    }
    const value = this.approveResponses.shift();
    if (value === undefined) {
      throw new ApiError(ApiErrorKind.Unknown, 0, 0, 'unexpected approve readback', '', '');
    }
    if (value instanceof ApiError) {
      throw value;
    }
    if (value instanceof DetailDeferred) {
      return value.promise;
    }
    return value;
  }

  async mergePullRequest(ref: RepositoryItemRef, options?: MergePullRequestOptions,
    cancel?: CancellationSignal): Promise<PullRequestDetail> {
    this.mergeCalls++;
    this.mergeOptions.push(options);
    if (this.mergeError !== undefined) {
      throw this.mergeError;
    }
    const value = this.mergeResponses.shift();
    if (value === undefined) {
      throw new ApiError(ApiErrorKind.Unknown, 0, 0, 'unexpected merge request', '', '');
    }
    if (value instanceof ApiError) {
      throw value;
    }
    if (value instanceof DetailDeferred) {
      return value.promise;
    }
    return value;
  }

  async closePullRequest(ref: RepositoryItemRef,
    cancel?: CancellationSignal): Promise<PullRequestDetail> {
    this.closeCalls++;
    if (this.closeError !== undefined) {
      throw this.closeError;
    }
    const value = this.closeResponses.shift();
    if (value === undefined) {
      throw new ApiError(ApiErrorKind.Unknown, 0, 0, 'unexpected close readback', '', '');
    }
    if (value instanceof ApiError) {
      throw value;
    }
    if (value instanceof DetailDeferred) {
      return value.promise;
    }
    return value;
  }

  async addPullRequestRole(ref: RepositoryItemRef, role: CollaborationRole,
    logins: string[], cancel?: CancellationSignal): Promise<void> {
    if (this.roleDeferred !== undefined) {
      await this.roleDeferred.promise;
    }
  }

  async removePullRequestRole(ref: RepositoryItemRef, role: CollaborationRole,
    logins: string[], cancel?: CancellationSignal): Promise<void> {
  }

  async setPullRequestMergers(ref: RepositoryItemRef, logins: string[],
    cancel?: CancellationSignal): Promise<void> {
  }

  async pullRequestPolicy(owner: string, repo: string,
    cancel?: CancellationSignal): Promise<PullRequestPolicy> {
    if (this.policyFailure !== undefined) {
      throw this.policyFailure;
    }
    const value = this.policyResponses.shift();
    if (value === undefined) {
      return new PullRequestPolicy();
    }
    if (value instanceof ApiError) {
      throw value;
    }
    if (value instanceof PolicyDeferred) {
      return value.promise;
    }
    return value;
  }

  async updatePullRequestPolicy(owner: string, repo: string, update: PullRequestPolicyUpdate,
    cancel?: CancellationSignal): Promise<PullRequestPolicy> {
    return new PullRequestPolicy(update.requiredReviewers, update.requiredApprovers,
      update.requiredTesters);
  }
}

class TodoState {
  completed: boolean = false;
}

const REF: RepositoryItemRef = new RepositoryItemRef('owner', 'repo', 42);

function detail(head: string = 'head-a', reviewerStatus: string = 'optional',
  title: string = 'Pull request', approverStatus: string = 'pending',
  commentCount: number = 0): PullRequestDetail {
  return new PullRequestDetail(REF, title, 'Body', 'open', false, '', true,
    head, 'base-a', 'https://atomgit.com/owner/repo/pulls/42',
    '2026-11-18T09:00:00Z', 'author',
    [new ApprovalReviewer('alice', 'Alice', reviewerStatus)], false,
    MergeGateStatus.Passed, PullRequestMergeState.allPassed(), 'feature', 'main',
    [new PullRequestApprover('alice', 'Alice', approverStatus)], 'squash', commentCount);
}

function mergedDetail(title: string = 'Pull request'): PullRequestDetail {
  return new PullRequestDetail(REF, title, 'Body', 'merged', true,
    '2026-11-18T10:00:00Z', true, 'head-a', 'base-a',
    'https://atomgit.com/owner/repo/pulls/42', '2026-11-18T10:00:00Z', 'author',
    [new ApprovalReviewer('alice', 'Alice', 'true')], false,
    MergeGateStatus.Passed, PullRequestMergeState.allPassed(), 'feature', 'main',
    [new PullRequestApprover('alice', 'Alice', 'true')]);
}

function closedDetail(title: string = 'Closed pull request'): PullRequestDetail {
  return new PullRequestDetail(REF, title, 'Body', 'closed', false, '', false,
    'head-a', 'base-a', 'https://atomgit.com/owner/repo/pulls/42',
    '2026-11-18T10:00:00Z', 'author',
    [new ApprovalReviewer('alice', 'Alice', 'optional')], false,
    MergeGateStatus.NotReported, PullRequestMergeState.notReported(), 'feature', 'main',
    [new PullRequestApprover('alice', 'Alice', 'pending')], 'merge');
}

function permissionDeniedDetail(): PullRequestDetail {
  return new PullRequestDetail(REF, 'Pull request', 'Body', 'open', false, '', true,
    'head-a', 'base-a', 'https://atomgit.com/owner/repo/pulls/42',
    '2026-11-18T09:00:00Z', 'author',
    [new ApprovalReviewer('alice', 'Alice', 'optional')], false,
    MergeGateStatus.Passed,
    new PullRequestMergeState(true, MergeGateStatus.Failed, MergeGateStatus.Failed,
      MergeGateStatus.Failed, MergeGateStatus.Passed, MergeGateStatus.Passed,
      MergeGateStatus.Passed, MergeGateStatus.Failed, MergeGateStatus.Passed,
      MergeGateStatus.Passed, MergeGateStatus.Passed, MergeGateStatus.Passed, false,
      'You are in project members list, but do not have PUSH permission.'),
    'feature', 'main');
}

function noGatesDetail(): PullRequestDetail {
  return new PullRequestDetail(REF, 'No gates', 'Body', 'open', false, '', true,
    'head-a', 'base-a', 'https://atomgit.com/owner/repo/pulls/42',
    '2026-11-18T09:00:00Z', 'author',
    [new ApprovalReviewer('alice', 'Alice', 'optional')], false,
    MergeGateStatus.Passed, PullRequestMergeState.notReported(), 'feature', 'main');
}

function comment(id: string, parentId: string = '', body: string = 'Hello'): CollaborationComment {
  return new CollaborationComment(id, body, 'alice', '', '2026-11-18T09:01:00Z',
    'pr_comment', 'discussion-1', parentId, false);
}

function commit(sha: string = 'abc123456789', message: string = 'Fix bug'): PullRequestCommit {
  return new PullRequestCommit(sha, message, 'alice', 'Alice',
    '2026-12-08T10:00:00+08:00', 'https://atomgit.com/owner/repo/commit/' + sha);
}

function firstPage(request: PageRequest = new OffsetPageRequest(1, 20)):
  Page<CollaborationComment> {
  return Page.empty<CollaborationComment>(request);
}

export default function pullRequestDetailStoreTest() {
  describe('PullRequestDetailStore', () => {
    it('keeps_successful_sections_when_comments_fail', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const commentsError = new ApiError(ApiErrorKind.Forbidden, 403, 403,
        'forbidden', '', '/comments');
      repository.commentResponses.push(commentsError);
      repository.fileResponses.push([new PullRequestFile('a.ts', 'modified', 1, 1, '@@ -1 +1 @@')]);
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        expect(store.detail?.title).assertEqual('Pull request');
        expect(store.files.length).assertEqual(1);
        expect(store.commentsError === commentsError).assertTrue();
        expect(store.commentsErrorMessage.length > 0).assertTrue();
        expect(store.loadingDetail).assertFalse();
        expect(store.loadingComments).assertFalse();
        expect(store.loadingFiles).assertFalse();
      });
    });

    it('keeps_comments_and_files_when_detail_fails', 0, () => {
      const repository = new FakePullRequestRepository();
      const detailError = new ApiError(ApiErrorKind.Network, 0, 0,
        'offline', '', '/pulls/42');
      repository.detailResponses.push(detailError);
      repository.commentResponses.push(new Page<CollaborationComment>([comment('c1')],
        new OffsetPageRequest(1, 20)));
      repository.fileResponses.push([new PullRequestFile('a.ts', 'modified', 1, 0)]);
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        expect(store.detail === undefined).assertTrue();
        expect(store.detailError === detailError).assertTrue();
        expect(store.comments.length).assertEqual(1);
        expect(store.files.length).assertEqual(1);
      });
    });

    it('keeps_detail_and_comments_when_files_fail', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      repository.commentResponses.push(new Page<CollaborationComment>([comment('c1')],
        new OffsetPageRequest(1, 20)));
      const filesError = new ApiError(ApiErrorKind.ServerError, 500, 500,
        'failed', '', '/files');
      repository.fileResponses.push(filesError);
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        expect(store.detail?.title).assertEqual('Pull request');
        expect(store.comments.length).assertEqual(1);
        expect(store.files.length).assertEqual(0);
        expect(store.filesError === filesError).assertTrue();
      });
    });

    it('loads_more_comments_with_the_next_page_request', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      repository.commentResponses.push(new Page<CollaborationComment>([comment('c1')],
        new OffsetPageRequest(1, 20), new OffsetPageRequest(2, 20)));
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        expect(store.commentsHasMore).assertTrue();
        repository.commentResponses.push(new Page<CollaborationComment>([comment('c2')],
          new OffsetPageRequest(2, 20)));
        return store.loadMoreComments();
      }).then(() => {
        expect(store.comments.length).assertEqual(2);
        const lastRequest = repository.commentRequests[repository.commentRequests.length - 1];
        expect(lastRequest instanceof OffsetPageRequest).assertTrue();
        const next: OffsetPageRequest = lastRequest instanceof OffsetPageRequest
          ? lastRequest : new OffsetPageRequest();
        expect(next.page).assertEqual(2);
        expect(store.commentsHasMore).assertFalse();
      });
    });

    it('clears_draft_only_after_comment_readback_confirmation', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      let callbackCount = 0;
      let callbackKey = '';
      store.setCommentSucceededCallback((ref: RepositoryItemRef) => {
        callbackCount++;
        callbackKey = ref.key();
      });
      return store.open(REF).then(() => {
        store.setCommentDraft('Hello');
        const add = new VoidDeferred();
        repository.addDeferred = add;
        const comments = new CommentPageDeferred();
        repository.commentResponses.push(comments);
        const sending = store.sendComment();
        expect(repository.addCalls).assertEqual(1);
        expect(store.commentDraft).assertEqual('Hello');
        add.resolve();
        comments.resolve(new Page<CollaborationComment>([comment('new-comment')],
          new OffsetPageRequest(1, 20)));
        return sending;
      }).then((confirmed: boolean) => {
        expect(confirmed).assertTrue();
        expect(store.commentDraft).assertEqual('');
        expect(store.commentSubmissionConfirmed).assertTrue();
        expect(store.comments[0].id).assertEqual('new-comment');
        expect(store.detail?.commentCount).assertEqual(1);
        expect(callbackCount).assertEqual(1);
        expect(callbackKey).assertEqual('owner/repo#42');
      });
    });

    it('does_not_double_count_comments_after_concurrent_refresh', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail('head-a', 'optional', 'Pull request', 'pending', 1));
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      store.setCommentDraft('Hello');
      const add = new VoidDeferred();
      repository.addDeferred = add;
      const comments = new CommentPageDeferred();
      repository.commentResponses.push(comments);
      const sending = store.sendComment();
      repository.detailResponses.push(detail('head-a', 'optional', 'Pull request', 'pending', 2));
      await store.refreshDetail();
      expect(store.detail?.commentCount).assertEqual(2);
      add.resolve();
      comments.resolve(new Page<CollaborationComment>([comment('new-comment')],
        new OffsetPageRequest(1, 20)));
      expect(await sending).assertTrue();
      expect(store.detail?.commentCount).assertEqual(2);
    });

    it('keeps_draft_and_api_error_when_comment_write_fails', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const writeError = new ApiError(ApiErrorKind.Unprocessable, 422, 422,
        'invalid', '', '/comments');
      repository.addError = writeError;
      const store = new PullRequestDetailStore(repository, 'alice');
      let callbackCount = 0;
      store.setCommentSucceededCallback(() => {
        callbackCount++;
      });
      return store.open(REF).then(() => {
        store.setCommentDraft('Keep me');
        return store.sendComment();
      }).then((sent: boolean) => {
        expect(sent).assertFalse();
        expect(store.commentDraft).assertEqual('Keep me');
        expect(store.commentError === writeError).assertTrue();
        expect(store.commentSubmissionConfirmed).assertFalse();
        expect(callbackCount).assertEqual(0);
      });
    });

    it('suppresses_duplicate_comment_submissions', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        store.setCommentDraft('Only once');
        const add = new VoidDeferred();
        repository.addDeferred = add;
        repository.commentResponses.push(new Page<CollaborationComment>(
          [comment('only-once', '', 'Only once')], new OffsetPageRequest(1, 20)));
        const first = store.sendComment();
        const second = store.sendComment();
        expect(repository.addCalls).assertEqual(1);
        add.resolve();
        return Promise.all([first, second]);
      }).then((results) => {
        expect(results[0]).assertTrue();
        expect(results[1]).assertFalse();
        expect(repository.addCalls).assertEqual(1);
      });
    });

    it('blocks_approve_when_preflight_head_changed', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail('head-a'));
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        repository.approveError = new PullRequestHeadMismatchError('head-a', 'head-b');
        repository.detailResponses.push(detail('head-b'));
        return store.approve();
      }).then((approved: boolean) => {
        expect(approved).assertFalse();
        expect(repository.approveCalls).assertEqual(1);
        expect(store.approvalNeedsReview).assertTrue();
        expect(store.approvalState).assertEqual(ApprovalUiState.NeedsReview);
        expect(store.approvalError instanceof PullRequestHeadMismatchError).assertTrue();
        expect(store.canApprove()).assertFalse();
        store.markLatestHeadReviewed();
        expect(store.approvalNeedsReview).assertFalse();
        expect(store.canApprove()).assertTrue();
      });
    });

    it('refreshes_latest_head_when_repository_rejects_a_head_race', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail('head-a'));
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        repository.detailResponses.push(detail('head-c'));
        repository.approveError = new PullRequestHeadMismatchError('head-a', 'head-c');
        return store.approve();
      }).then((approved: boolean) => {
        expect(approved).assertFalse();
        expect(store.approvalNeedsReview).assertTrue();
        expect(store.detail?.headSha).assertEqual('head-c');
        expect(store.approvalError instanceof PullRequestHeadMismatchError).assertTrue();
      });
    });

    it('shows_success_only_after_approval_readback_and_does_not_touch_todo', 0, () => {
      const repository = new FakePullRequestRepository();
      const todo = new TodoState();
      let callbackCount = 0;
      repository.detailResponses.push(detail('head-a', 'optional'));
      const store = new PullRequestDetailStore(repository, 'alice', 20,
        new PullRequestFilesOptions(), () => {
          callbackCount++;
        });
      return store.open(REF).then(() => {
        repository.approveResponses.push(detail('head-a', 'optional', 'Pull request', 'true'));
        return store.approve();
      }).then((approved: boolean) => {
        expect(approved).assertTrue();
        expect(repository.approveCalls).assertEqual(1);
        expect(store.approvalState).assertEqual(ApprovalUiState.Confirmed);
        expect(store.approvalReadbackConfirmed).assertTrue();
        expect(store.approvalReadbackHeadSha).assertEqual('head-a');
        expect(callbackCount).assertEqual(1);
        expect(todo.completed).assertFalse();
      });
    });

    it('suppresses_duplicate_approval_submissions', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail('head-a'));
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        repository.approveResponses.push(detail('head-a', 'optional', 'Pull request', 'true'));
        const approve = new VoidDeferred();
        repository.approveDeferred = approve;
        const first = store.approve();
        const second = store.approve();
        approve.resolve();
        return Promise.all([first, second]);
      }).then((results) => {
        expect(results[0]).assertTrue();
        expect(results[1]).assertFalse();
        expect(repository.approveCalls).assertEqual(1);
      });
    });

    it('keeps_approval_api_error_unchanged', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail('head-a'));
      const writeError = new ApiError(ApiErrorKind.RateLimited, 429, 429,
        'slow down', 'trace', '/review');
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        repository.approveError = writeError;
        return store.approve();
      }).then((approved: boolean) => {
        expect(approved).assertFalse();
        expect(store.approvalError === writeError).assertTrue();
        expect(store.approvalReadbackConfirmed).assertFalse();
      });
    });

    it('merges_when_server_allows_the_current_user_without_assignment', 0, () => {
      const repository = new FakePullRequestRepository();
      let callbackCount = 0;
      repository.detailResponses.push(detail('head-a', 'optional'));
      repository.mergeResponses.push(mergedDetail());
      const store = new PullRequestDetailStore(repository, 'owner', 20,
        new PullRequestFilesOptions(), () => {}, () => {}, (_ref: RepositoryItemRef) => {
          callbackCount++;
        });
      return store.open(REF).then(() => {
        expect(store.canMerge()).assertTrue();
        return store.merge();
      }).then((merged: boolean) => {
        expect(merged).assertTrue();
        expect(repository.mergeCalls).assertEqual(1);
        expect(repository.mergeOptions[0]?.expectedHeadSha).assertEqual('head-a');
        expect(repository.mergeOptions[0]?.mergeMethod).assertEqual('squash');
        expect(store.mergeState).assertEqual(MergeUiState.Confirmed);
        expect(store.mergeReadbackConfirmed).assertTrue();
        expect(store.detail?.merged).assertTrue();
        expect(callbackCount).assertEqual(1);
      });
    });

    it('surfaces_the_server_permission_gate_without_claiming_success', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(permissionDeniedDetail());
      repository.mergeError = new PullRequestMergeBlockedError(
        '你没有 Merge 该 Pull Request 的权限。');
      const store = new PullRequestDetailStore(repository, 'reader');
      return store.open(REF).then(() => {
        expect(store.canMerge()).assertFalse();
        expect(store.mergeBlockedReason()).assertEqual('你没有 Merge 该 Pull Request 的权限。');
        return store.merge();
      }).then((merged: boolean) => {
        expect(merged).assertFalse();
        expect(repository.mergeCalls).assertEqual(0);
        expect(store.mergeState).assertEqual(MergeUiState.Idle);
        expect(store.mergeReadbackConfirmed).assertFalse();
        expect(store.mergeErrorMessage).assertEqual('你没有 Merge 该 Pull Request 的权限。');
      });
    });

    it('keeps_merge_unconfirmed_when_readback_is_not_merged', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail('head-a', 'optional'));
      repository.mergeResponses.push(detail('head-a', 'optional'));
      const store = new PullRequestDetailStore(repository, 'owner');
      return store.open(REF).then(() => {
        return store.merge();
      }).then((merged: boolean) => {
        expect(merged).assertFalse();
        expect(store.mergeState).assertEqual(MergeUiState.Unknown);
        expect(store.mergeReadbackConfirmed).assertFalse();
        expect(store.mergeErrorMessage.length > 0).assertTrue();
      });
    });

    it('ignores_stale_detail_response', 0, () => {
      const repository = new FakePullRequestRepository();
      const store = new PullRequestDetailStore(repository, 'alice');
      store.ref = REF;
      const first = new DetailDeferred();
      const second = new DetailDeferred();
      repository.detailResponses.push(first);
      repository.detailResponses.push(second);
      const firstLoad = store.refreshDetail();
      const secondLoad = store.refreshDetail();
      second.resolve(detail('head-b', 'optional', 'New response'));
      return secondLoad.then(() => {
        first.resolve(detail('head-c', 'optional', 'Old response'));
        return firstLoad;
      }).then(() => {
        expect(store.detail?.title).assertEqual('New response');
        expect(store.detail?.headSha).assertEqual('head-b');
      });
    });

    it('keeps_confirmed_approval_when_an_older_detail_refresh_finishes', 0, async () => {
      const repository = new FakePullRequestRepository();
      const initial = detail();
      repository.detailResponses.push(initial);
      const store = new PullRequestDetailStore(repository, 'alice');
      let callbackCount = 0;
      store.setApprovalSucceededCallback(() => {
        callbackCount++;
      });
      await store.open(REF);
      const stale = new DetailDeferred();
      repository.detailResponses.push(stale);
      const refreshing = store.refreshDetail();
      expect(store.loadingDetail).assertTrue();
      const confirmed = detail('head-a', 'optional', 'Confirmed approval', 'true');
      repository.approveResponses.push(confirmed);
      const write = new VoidDeferred();
      repository.approveDeferred = write;
      const approving = store.approve();
      expect(repository.detailSignals[1]?.isCanceled()).assertTrue();
      expect(store.loadingDetail).assertFalse();
      await Promise.resolve();
      expect(repository.approveCalls).assertEqual(1);
      await store.refreshDetail();
      expect(repository.detailCalls).assertEqual(2);
      expect(store.detail === initial).assertTrue();
      expect(store.approving).assertTrue();
      expect(store.canApprove()).assertFalse();
      write.resolve();
      expect(await approving).assertTrue();
      stale.resolve(detail('head-a', 'optional', 'Old response'));
      await refreshing;
      expect(store.detail === confirmed).assertTrue();
      expect(store.approvalState).assertEqual(ApprovalUiState.Confirmed);
      expect(store.approvalReadbackConfirmed).assertTrue();
      expect(store.approvalReadbackHeadSha).assertEqual('head-a');
      expect(store.canApprove()).assertFalse();
      expect(store.loadingDetail).assertFalse();
      expect(callbackCount).assertEqual(1);
    });

    it('keeps_confirmed_merge_when_an_older_detail_refresh_finishes', 0, async () => {
      const repository = new FakePullRequestRepository();
      const initial = detail();
      repository.detailResponses.push(initial);
      const store = new PullRequestDetailStore(repository, 'alice');
      let callbackCount = 0;
      store.setMergeSucceededCallback(() => {
        callbackCount++;
      });
      await store.open(REF);
      const stale = new DetailDeferred();
      repository.detailResponses.push(stale);
      const refreshing = store.refreshDetail();
      expect(store.loadingDetail).assertTrue();
      const readback = new DetailDeferred();
      repository.mergeResponses.push(readback);
      const merging = store.merge();
      expect(repository.detailSignals[1]?.isCanceled()).assertTrue();
      expect(store.loadingDetail).assertFalse();
      await store.refreshDetail();
      expect(repository.detailCalls).assertEqual(2);
      expect(store.detail === initial).assertTrue();
      expect(store.merging).assertTrue();
      expect(store.canMerge()).assertFalse();
      const confirmed = mergedDetail('Confirmed merge');
      readback.resolve(confirmed);
      expect(await merging).assertTrue();
      stale.resolve(detail('head-a', 'optional', 'Old response'));
      await refreshing;
      expect(store.detail === confirmed).assertTrue();
      expect(store.mergeState).assertEqual(MergeUiState.Confirmed);
      expect(store.mergeReadbackConfirmed).assertTrue();
      expect(store.canMerge()).assertFalse();
      expect(store.canApprove()).assertFalse();
      expect(store.loadingDetail).assertFalse();
      expect(callbackCount).assertEqual(1);
    });

    it('keeps_unknown_approval_locked_until_a_new_status_check', 0, async () => {
      const repository = new FakePullRequestRepository();
      const initial = detail();
      repository.detailResponses.push(initial);
      const store = new PullRequestDetailStore(repository, 'alice');
      let callbackCount = 0;
      store.setApprovalSucceededCallback(() => {
        callbackCount++;
      });
      await store.open(REF);
      const stale = new DetailDeferred();
      repository.detailResponses.push(stale);
      const refreshing = store.refreshDetail();
      const unknown = new PullRequestActionUnknownError(
        new ApiError(ApiErrorKind.Network, 0, 0, 'offline', '', '/review'), 'write');
      repository.approveError = unknown;
      expect(await store.approve()).assertFalse();
      expect(store.approvalState).assertEqual(ApprovalUiState.Unknown);
      stale.resolve(detail('head-a', 'optional', 'Old response'));
      await refreshing;
      expect(store.detail === initial).assertTrue();
      expect(store.approvalState).assertEqual(ApprovalUiState.Unknown);
      expect(store.approvalError === unknown).assertTrue();
      expect(store.approvalReadbackConfirmed).assertFalse();
      expect(store.canApprove()).assertFalse();
      expect(store.canCheckStatus()).assertTrue();
      expect(store.loadingDetail).assertFalse();
      expect(callbackCount).assertEqual(0);
      const confirmed = detail('head-a', 'optional', 'Confirmed approval', 'true');
      repository.detailResponses.push(confirmed);
      await store.checkStatus();
      expect(store.detail === confirmed).assertTrue();
      expect(store.approvalState).assertEqual(ApprovalUiState.Confirmed);
      expect(store.approvalReadbackConfirmed).assertTrue();
      expect(store.canApprove()).assertFalse();
      expect(store.canCheckStatus()).assertFalse();
      expect(repository.approveCalls).assertEqual(1);
      expect(callbackCount).assertEqual(1);
    });

    it('keeps_unknown_merge_locked_until_a_new_status_check', 0, async () => {
      const repository = new FakePullRequestRepository();
      const initial = detail();
      repository.detailResponses.push(initial);
      const store = new PullRequestDetailStore(repository, 'alice');
      let callbackCount = 0;
      store.setMergeSucceededCallback(() => {
        callbackCount++;
      });
      await store.open(REF);
      const stale = new DetailDeferred();
      repository.detailResponses.push(stale);
      const refreshing = store.refreshDetail();
      const unknown = new PullRequestActionUnknownError(
        new ApiError(ApiErrorKind.Network, 0, 0, 'offline', '', '/merge'), 'write');
      repository.mergeError = unknown;
      expect(await store.merge()).assertFalse();
      expect(store.mergeState).assertEqual(MergeUiState.Unknown);
      stale.resolve(detail('head-a', 'optional', 'Old response'));
      await refreshing;
      expect(store.detail === initial).assertTrue();
      expect(store.mergeState).assertEqual(MergeUiState.Unknown);
      expect(store.mergeError === unknown).assertTrue();
      expect(store.mergeReadbackConfirmed).assertFalse();
      expect(store.canMerge()).assertFalse();
      expect(store.canCheckStatus()).assertTrue();
      expect(store.loadingDetail).assertFalse();
      expect(callbackCount).assertEqual(0);
      const confirmed = mergedDetail('Confirmed merge');
      repository.detailResponses.push(confirmed);
      await store.checkStatus();
      expect(store.detail === confirmed).assertTrue();
      expect(store.mergeState).assertEqual(MergeUiState.Confirmed);
      expect(store.mergeReadbackConfirmed).assertTrue();
      expect(store.canMerge()).assertFalse();
      expect(store.canCheckStatus()).assertFalse();
      expect(repository.mergeCalls).assertEqual(1);
      expect(callbackCount).assertEqual(1);
    });

    it('cancels_approval_when_opening_another_pull_request', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      const write = new VoidDeferred();
      repository.approveDeferred = write;
      repository.approveResponses.push(detail());
      const approving = store.approve();
      const nextRef = new RepositoryItemRef('owner', 'repo', 43);
      const nextDetail = new PullRequestDetail(nextRef, 'Next pull request', 'Body',
        'open', false, '', true, 'head-b', 'base-b', '', '', 'author');
      repository.detailResponses.push(nextDetail);
      await store.open(nextRef);
      write.resolve();
      expect(await approving).assertFalse();
      expect(store.ref?.key()).assertEqual(nextRef.key());
      expect(store.detail === nextDetail).assertTrue();
      expect(store.approvalState).assertEqual(ApprovalUiState.Idle);
      expect(store.approvalReadbackConfirmed).assertFalse();
      expect(store.approving).assertFalse();
      expect(store.loadingDetail).assertFalse();
      expect(repository.approveCalls).assertEqual(1);
    });

    it('cancels_merge_when_opening_another_pull_request', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      let callbackCount = 0;
      store.setMergeSucceededCallback(() => {
        callbackCount++;
      });
      await store.open(REF);
      const readback = new DetailDeferred();
      repository.mergeResponses.push(readback);
      const merging = store.merge();
      const nextRef = new RepositoryItemRef('owner', 'repo', 43);
      const nextDetail = new PullRequestDetail(nextRef, 'Next pull request', 'Body',
        'open', false, '', true, 'head-b', 'base-b', '', '', 'author');
      repository.detailResponses.push(nextDetail);
      await store.open(nextRef);
      readback.resolve(mergedDetail());
      expect(await merging).assertFalse();
      expect(store.ref?.key()).assertEqual(nextRef.key());
      expect(store.detail === nextDetail).assertTrue();
      expect(store.mergeState).assertEqual(MergeUiState.Idle);
      expect(store.mergeReadbackConfirmed).assertFalse();
      expect(store.merging).assertFalse();
      expect(store.loadingDetail).assertFalse();
      expect(callbackCount).assertEqual(0);
    });

    it('cancellation_prevents_late_detail_response_from_updating_store', 0, () => {
      const repository = new FakePullRequestRepository();
      const store = new PullRequestDetailStore(repository, 'alice');
      store.ref = REF;
      const pending = new DetailDeferred();
      repository.detailResponses.push(pending);
      const load = store.refreshDetail();
      store.cancelPending();
      pending.resolve(detail('head-a'));
      return load.then(() => {
        expect(store.detail === undefined).assertTrue();
        expect(store.detailError === undefined).assertTrue();
        expect(store.loadingDetail).assertFalse();
      });
    });

    it('blocks_approve_for_the_author_and_non_approvers', 0, () => {
      const authorRepository = new FakePullRequestRepository();
      authorRepository.detailResponses.push(detail());
      const authorStore = new PullRequestDetailStore(authorRepository, 'author');
      const nonReviewerRepository = new FakePullRequestRepository();
      nonReviewerRepository.detailResponses.push(detail());
      const nonReviewerStore = new PullRequestDetailStore(nonReviewerRepository, 'bob');
      return authorStore.open(REF).then(() => {
        expect(authorStore.canApprove()).assertFalse();
        expect(authorStore.approveBlockedReason()).assertEqual('你是该 Pull Request 的作者。');
        return authorStore.approve();
      }).then((approved: boolean) => {
        expect(approved).assertFalse();
        expect(authorRepository.approveCalls).assertEqual(0);
        return nonReviewerStore.open(REF);
      }).then(() => {
        expect(nonReviewerStore.canApprove()).assertFalse();
        expect(nonReviewerStore.approveBlockedReason())
          .assertEqual('你不是被指派的 Approver。');
        return nonReviewerStore.approve();
      }).then((approved: boolean) => {
        expect(approved).assertFalse();
        expect(nonReviewerRepository.approveCalls).assertEqual(0);
      });
    });

    it('locks_approve_after_an_unknown_write_and_reconciles_on_check_status', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail('head-a'));
      let callbackCount = 0;
      const store = new PullRequestDetailStore(repository, 'alice', 20,
        new PullRequestFilesOptions(), () => {
          callbackCount++;
        });
      return store.open(REF).then(() => {
        repository.approveError = new PullRequestActionUnknownError(
          new ApiError(ApiErrorKind.Network, 0, 0, 'offline', '', '/review'), 'write');
        return store.approve();
      }).then((approved: boolean) => {
        expect(approved).assertFalse();
        expect(store.approvalState).assertEqual(ApprovalUiState.Unknown);
        expect(store.canApprove()).assertFalse();
        expect(store.canCheckStatus()).assertTrue();
        repository.detailResponses.push(detail('head-a', 'optional', 'Pull request', 'true'));
        return store.checkStatus();
      }).then(() => {
        expect(store.approvalState).assertEqual(ApprovalUiState.Confirmed);
        expect(store.approvalReadbackConfirmed).assertTrue();
        expect(callbackCount).assertEqual(1);
        expect(store.canCheckStatus()).assertFalse();
      });
    });

    it('never_offers_merge_when_mergeable_state_is_not_reported', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(noGatesDetail());
      const store = new PullRequestDetailStore(repository, 'owner');
      return store.open(REF).then(() => {
        expect(store.canMerge()).assertFalse();
        expect(store.mergeBlockedReason().indexOf('未报告') >= 0).assertTrue();
        return store.merge();
      }).then((merged: boolean) => {
        expect(merged).assertFalse();
        expect(repository.mergeCalls).assertEqual(0);
      });
    });

    it('allows_the_author_to_close_without_push_permission', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(permissionDeniedDetail());
      repository.closeResponses.push(closedDetail());
      let callbackCount = 0;
      const store = new PullRequestDetailStore(repository, 'author', 20,
        new PullRequestFilesOptions(), () => {}, () => {}, () => {}, () => {
          callbackCount++;
        });
      return store.open(REF).then(() => {
        expect(store.canClose()).assertTrue();
        expect(store.closeStatusLabel()).assertEqual('可关闭');
        return store.close();
      }).then((closed: boolean) => {
        expect(closed).assertTrue();
        expect(repository.closeCalls).assertEqual(1);
        expect(store.detail?.state).assertEqual('closed');
        expect(store.closeState).assertEqual(CloseUiState.Confirmed);
        expect(callbackCount).assertEqual(1);
      });
    });

    it('blocks_close_for_non_authors_without_push_permission', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(permissionDeniedDetail());
      const store = new PullRequestDetailStore(repository, 'reader');
      return store.open(REF).then(() => {
        expect(store.canClose()).assertFalse();
        expect(store.closeBlockedReason()).assertEqual('仅作者或仓库成员可关闭。');
        return store.close();
      }).then((closed: boolean) => {
        expect(closed).assertFalse();
        expect(repository.closeCalls).assertEqual(0);
        expect(store.closeErrorMessage.length > 0).assertTrue();
      });
    });

    it('allows_push_permitted_viewers_to_close', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      repository.closeResponses.push(closedDetail());
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        expect(store.canClose()).assertTrue();
        return store.close();
      }).then((closed: boolean) => {
        expect(closed).assertTrue();
        expect(store.closeState).assertEqual(CloseUiState.Confirmed);
      });
    });

    it('never_offers_close_for_merged_requests', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(mergedDetail());
      const store = new PullRequestDetailStore(repository, 'author');
      return store.open(REF).then(() => {
        expect(store.canClose()).assertFalse();
        expect(store.closeStatusLabel()).assertEqual('已合并');
        return store.close();
      }).then((closed: boolean) => {
        expect(closed).assertFalse();
        expect(repository.closeCalls).assertEqual(0);
      });
    });

    it('shows_the_closed_state_without_close_action', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(closedDetail());
      const store = new PullRequestDetailStore(repository, 'author');
      return store.open(REF).then(() => {
        expect(store.canClose()).assertFalse();
        expect(store.closeStatusLabel()).assertEqual('已关闭');
      });
    });

    it('locks_close_after_an_unknown_write_and_reconciles_on_check_status', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      let callbackCount = 0;
      const store = new PullRequestDetailStore(repository, 'alice', 20,
        new PullRequestFilesOptions(), () => {}, () => {}, () => {}, () => {
          callbackCount++;
        });
      return store.open(REF).then(() => {
        repository.closeError = new PullRequestActionUnknownError(
          new ApiError(ApiErrorKind.Network, 0, 0, 'offline', '', '/pulls'), 'write');
        return store.close();
      }).then((closed: boolean) => {
        expect(closed).assertFalse();
        expect(store.closeState).assertEqual(CloseUiState.Unknown);
        expect(store.canClose()).assertFalse();
        expect(store.canCheckStatus()).assertTrue();
        repository.detailResponses.push(closedDetail());
        return store.checkStatus();
      }).then(() => {
        expect(store.closeState).assertEqual(CloseUiState.Confirmed);
        expect(store.canCheckStatus()).assertFalse();
        expect(callbackCount).assertEqual(1);
      });
    });

    it('notifies_host_when_merge_mismatch_recovery_finds_merged', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      let callbackCount = 0;
      store.setMergeSucceededCallback(() => {
        callbackCount++;
      });
      await store.open(REF);
      repository.mergeError = new PullRequestMergeHeadMismatchError('head-a', 'head-b');
      repository.detailResponses.push(mergedDetail());
      expect(await store.merge()).assertFalse();
      expect(store.mergeState).assertEqual(MergeUiState.Confirmed);
      expect(store.mergeReadbackConfirmed).assertTrue();
      expect(store.mergeErrorMessage).assertEqual(PR_MERGE_HEAD_MISMATCH_MESSAGE);
      expect(callbackCount).assertEqual(1);
    });

    it('uses_chinese_fallback_for_management_errors', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      repository.policyFailure = new Error('boom');
      expect(await store.loadPolicy()).assertFalse();
      expect(store.manageError).assertEqual('请求失败，请稍后重试');
      expect(store.policy === undefined).assertTrue();
      repository.policyFailure = undefined;
      repository.policyResponses.push(new PullRequestPolicy(1, 2, 3));
      expect(await store.loadPolicy()).assertTrue();
      expect(store.policy?.requiredReviewers).assertEqual(1);
    });

    it('clears_approval_confirmation_when_head_changes_for_non_approver', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      repository.approveResponses.push(detail('head-a', 'optional', 'Pull request', 'true'));
      expect(await store.approve('head-a')).assertTrue();
      expect(store.approvalState).assertEqual(ApprovalUiState.Confirmed);
      expect(store.approvalReadbackConfirmed).assertTrue();
      const removed = new PullRequestDetail(REF, 'Pull request', 'Body', 'open', false, '', true,
        'head-b', 'base-a', 'https://atomgit.com/owner/repo/pulls/42',
        '2026-11-18T09:00:00Z', 'author',
        [new ApprovalReviewer('alice', 'Alice', 'optional')], false,
        MergeGateStatus.Passed, PullRequestMergeState.allPassed(), 'feature', 'main',
        [], 'squash');
      repository.detailResponses.push(removed);
      await store.refreshDetail();
      expect(store.approvalReadbackConfirmed).assertFalse();
      expect(store.approvalState).assertEqual(ApprovalUiState.Idle);
      expect(store.approvalNeedsReview).assertFalse();
      expect(store.canApprove()).assertFalse();
      repository.detailResponses.push(detail('head-b', 'optional', 'Pull request', 'pending'));
      await store.refreshDetail();
      expect(store.canApprove()).assertTrue();
      expect(store.approvalState).assertEqual(ApprovalUiState.Idle);
    });

    it('preserves_head_review_bookkeeping_on_close_readback', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail('head-a', 'optional', 'Pull request', 'pending'));
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      const closedAtNewHead = new PullRequestDetail(REF, 'Pull request', 'Body', 'closed',
        false, '', true, 'head-b', 'base-a', 'https://atomgit.com/owner/repo/pulls/42',
        '2026-11-18T09:00:00Z', 'author',
        [new ApprovalReviewer('alice', 'Alice', 'optional')], false,
        MergeGateStatus.Passed, PullRequestMergeState.allPassed(), 'feature', 'main',
        [new PullRequestApprover('alice', 'Alice', 'pending')], 'squash');
      repository.closeResponses.push(closedAtNewHead);
      expect(await store.close()).assertTrue();
      expect(store.detail?.headSha).assertEqual('head-b');
      expect(store.approvalNeedsReview).assertTrue();
      expect(store.approvalState).assertEqual(ApprovalUiState.NeedsReview);
      expect(store.approvalMessage).assertEqual(PR_HEAD_MISMATCH_MESSAGE);
      repository.detailResponses.push(detail('head-b', 'optional', 'Pull request', 'pending'));
      await store.refreshDetail();
      expect(store.approvalNeedsReview).assertTrue();
      store.markLatestHeadReviewed();
      expect(store.approvalNeedsReview).assertFalse();
      expect(store.canApprove()).assertTrue();
    });

    it('notifies_host_after_role_update', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      let callbackKey = '';
      store.setRoleSucceededCallback((ref: RepositoryItemRef) => {
        callbackKey = ref.key();
      });
      await store.open(REF);
      repository.detailResponses.push(detail());
      expect(await store.addRole(CollaborationRole.Reviewer, 'bob')).assertTrue();
      expect(callbackKey).assertEqual(REF.key());
    });

    it('rejects_merge_when_target_branch_changed', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      const retargeted = new PullRequestDetail(REF, 'Pull request', 'Body', 'open', false, '', true,
        'head-a', 'release', 'https://atomgit.com/owner/repo/pulls/42',
        '2026-11-18T09:00:00Z', 'author',
        [new ApprovalReviewer('alice', 'Alice', 'optional')], false,
        MergeGateStatus.Passed, PullRequestMergeState.allPassed(), 'feature', 'release',
        [new PullRequestApprover('alice', 'Alice', 'pending')], 'squash');
      repository.detailResponses.push(retargeted);
      await store.refreshDetail();
      expect(await store.merge('head-a', 'squash', 'main')).assertFalse();
      expect(repository.mergeCalls).assertEqual(0);
      expect(store.mergeErrorMessage).assertEqual('Merge 目标分支已变更，请重新确认。');
    });

    it('uses_the_requested_merge_method', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      repository.mergeResponses.push(mergedDetail());
      expect(await store.merge('head-a', 'merge')).assertTrue();
      expect(repository.mergeOptions.length).assertEqual(1);
      expect(repository.mergeOptions[0]?.mergeMethod).assertEqual('merge');
      repository.detailResponses.push(detail());
      await store.open(REF);
      repository.mergeResponses.push(mergedDetail());
      expect(await store.merge()).assertTrue();
      expect(repository.mergeOptions[1]?.mergeMethod).assertEqual('squash');
    });

    it('refuses_merge_without_an_expected_head', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail('', 'optional', 'Pull request', 'pending'));
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      expect(store.canMerge()).assertFalse();
      expect(store.mergeBlockedReason()).assertEqual('请先刷新 Pull Request 再 Merge。');
      expect(await store.merge()).assertFalse();
      expect(repository.mergeCalls).assertEqual(0);
      expect(store.mergeErrorMessage).assertEqual('请先刷新 Pull Request 再 Merge。');
    });

    it('reconciles_review_state_after_merge_head_mismatch', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail('head-a', 'optional', 'Pull request', 'pending'));
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      repository.mergeError = new PullRequestMergeHeadMismatchError('head-a', 'head-b');
      repository.detailResponses.push(detail('head-b', 'optional', 'Pull request', 'pending'));
      expect(await store.merge()).assertFalse();
      expect(store.detail?.headSha).assertEqual('head-b');
      expect(store.approvalNeedsReview).assertTrue();
      expect(store.approvalState).assertEqual(ApprovalUiState.NeedsReview);
      expect(store.approvalMessage).assertEqual(PR_HEAD_MISMATCH_MESSAGE);
      expect(store.canApprove()).assertFalse();
      store.markLatestHeadReviewed();
      expect(store.approvalNeedsReview).assertFalse();
    });

    it('notifies_host_when_check_status_reconciles_merged_close', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      let callbackCount = 0;
      const store = new PullRequestDetailStore(repository, 'alice', 20,
        new PullRequestFilesOptions(), () => {}, () => {}, () => {}, () => {
          callbackCount++;
        });
      await store.open(REF);
      repository.closeError = new PullRequestActionUnknownError(
        new ApiError(ApiErrorKind.Network, 0, 0, 'offline', '', '/pulls'), 'write');
      expect(await store.close()).assertFalse();
      expect(store.closeState).assertEqual(CloseUiState.Unknown);
      repository.detailResponses.push(mergedDetail());
      await store.checkStatus();
      expect(store.closeState).assertEqual(CloseUiState.Confirmed);
      expect(callbackCount).assertEqual(1);
    });

    it('uses_merger_role_name_in_save_messages', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      expect(await store.saveMergers('bob')).assertTrue();
      expect(store.manageMessage).assertEqual('已设置 Merger（服务端不回显该列表）。');
      expect(await store.saveMergers(' , ')).assertFalse();
      expect(store.manageError).assertEqual('请输入 Merger 登录名。');
    });

    it('loads_pull_request_commits_with_the_detail', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      repository.commitResponses.push([commit()]);
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        expect(store.commits.length).assertEqual(1);
        expect(store.commits[0].sha).assertEqual('abc123456789');
        expect(store.commits[0].message).assertEqual('Fix bug');
        expect(store.commits[0].authorLogin).assertEqual('alice');
        expect(store.commitsAtLimit).assertFalse();
        expect(store.loadingCommits).assertFalse();
      });
    });

    it('keeps_detail_and_comments_when_commits_fail', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      repository.commitResponses.push(new ApiError(ApiErrorKind.Network, 0, 0,
        'commits unavailable', '', '/pulls/commits'));
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        expect(store.detail !== undefined).assertTrue();
        expect(store.commitsErrorMessage.length > 0).assertTrue();
        expect(store.commentsErrorMessage.length).assertEqual(0);
        expect(store.loadingCommits).assertFalse();
        expect(store.commits.length).assertEqual(0);
      });
    });

    it('blocks_close_while_an_approve_is_in_flight', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        const deferred = new VoidDeferred();
        repository.approveDeferred = deferred;
        repository.approveResponses.push(detail('head-a', 'optional', 'Pull request', 'true'));
        const approval = store.approve('head-a');
        expect(store.canClose()).assertFalse();
        expect(store.closeStatusLabel()).assertEqual('暂不可用');
        deferred.resolve();
        return approval;
      }).then(() => {
        expect(store.canClose()).assertTrue();
        expect(store.closeStatusLabel()).assertEqual('可关闭');
      });
    });

    it('blocks_other_actions_after_an_unknown_close', 0, () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      return store.open(REF).then(() => {
        repository.closeError = new PullRequestActionUnknownError(
          new ApiError(ApiErrorKind.Network, 0, 0, 'offline', '', '/pulls'), 'write');
        return store.close();
      }).then((closed: boolean) => {
        expect(closed).assertFalse();
        expect(store.closeState).assertEqual(CloseUiState.Unknown);
        expect(store.canApprove()).assertFalse();
        expect(store.canMerge()).assertFalse();
        expect(store.closeStatusLabel()).assertEqual('未知');
      });
    });

    it('blocks_merge_while_an_approve_is_in_flight', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      const deferred = new VoidDeferred();
      repository.approveDeferred = deferred;
      repository.approveResponses.push(detail('head-a', 'optional', 'Pull request', 'true'));
      const approval = store.approve('head-a');
      expect(store.canMerge()).assertFalse();
      expect(await store.merge()).assertFalse();
      expect(repository.mergeCalls).assertEqual(0);
      deferred.resolve();
      expect(await approval).assertTrue();
      expect(store.canMerge()).assertTrue();
    });

    it('ignores_stale_policy_reads_after_reference_change', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      const stale = new PolicyDeferred();
      repository.policyResponses.push(stale);
      const loading = store.loadPolicy();
      expect(store.policyLoading).assertTrue();
      const nextRef = new RepositoryItemRef('owner', 'repo', 43);
      const nextDetail = new PullRequestDetail(nextRef, 'Next pull request', 'Body',
        'open', false, '', true, 'head-b', 'base-b', '', '', 'author');
      repository.detailResponses.push(nextDetail);
      await store.open(nextRef);
      stale.resolve(new PullRequestPolicy(2, 1, 0));
      await loading;
      expect(store.policy === undefined).assertTrue();
      expect(store.policyLoading).assertFalse();
      expect(store.ref?.key()).assertEqual(nextRef.key());
    });

    it('ignores_stale_role_updates_after_reference_change', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      const gate = new VoidDeferred();
      repository.roleDeferred = gate;
      const updating = store.addRole(CollaborationRole.Reviewer, 'bob');
      const nextRef = new RepositoryItemRef('owner', 'repo', 43);
      const nextDetail = new PullRequestDetail(nextRef, 'Next pull request', 'Body',
        'open', false, '', true, 'head-b', 'base-b', '', '', 'author');
      repository.detailResponses.push(nextDetail);
      await store.open(nextRef);
      gate.resolve();
      expect(await updating).assertFalse();
      expect(store.managingRoles).assertFalse();
      expect(store.manageMessage).assertEqual('');
      expect(store.ref?.key()).assertEqual(nextRef.key());
    });

    it('uses_role_names_in_policy_save_messages', 0, async () => {
      const repository = new FakePullRequestRepository();
      repository.detailResponses.push(detail());
      const store = new PullRequestDetailStore(repository, 'alice');
      await store.open(REF);
      repository.detailResponses.push(detail());
      expect(await store.savePolicy(new PullRequestPolicyUpdate(2, 1, 0))).assertTrue();
      expect(store.manageMessage)
        .assertEqual('已保存最低要求：Reviewer 2 名、Approver 1 名、测试人 0 名。');
      repository.detailResponses.push(detail());
      expect(await store.savePolicy(new PullRequestPolicyUpdate(0, 1, 0))).assertTrue();
      expect(store.manageMessage).assertEqual('已保存最低要求：Approver 1 名、测试人 0 名。');
    });

    it('does_not_clear_refreshing_when_an_older_open_finishes_late', 0, async () => {
      const repository = new FakePullRequestRepository();
      const older = new DetailDeferred();
      const newer = new DetailDeferred();
      repository.detailResponses.push(older, newer);
      const store = new PullRequestDetailStore(repository, 'alice');
      const firstOpen = store.open(REF);
      const secondRef = new RepositoryItemRef('owner', 'repo2', 43);
      const secondOpen = store.open(secondRef);
      older.resolve(detail());
      await new Promise<void>((resolve) => setTimeout(resolve, 0));
      expect(store.refreshing).assertTrue();
      newer.resolve(detail('head-a', 'optional', 'Newer'));
      await secondOpen;
      expect(store.refreshing).assertFalse();
      expect(store.detail?.title).assertEqual('Newer');
      await firstOpen;
    });
  });
}
