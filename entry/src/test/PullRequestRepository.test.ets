import { ArgumentMatchers, MockKit, describe, it, expect, when } from '@ohos/hypium';

import { ApiError, ApiErrorKind, buildApiError } from '../main/ets/common/ApiError';
import { CancellationSignal } from '../main/ets/common/Cancellation';
import { OffsetPageRequest } from '../main/ets/common/Pager';
import {
  MergeGateStatus,
  PullRequestCommit,
  PullRequestDetail,
  PullRequestFile,
  RepositoryItemRef
} from '../main/ets/model/CollaborationEntities';
import { HttpClient, HttpConfig, HttpResult } from '../main/ets/network/HttpClient';
import { HttpPort } from '../main/ets/network/HttpPort';
import { BackoffPolicy, HttpMethod } from '../main/ets/network/NetworkPolicy';
import { RequestSpec } from '../main/ets/network/RequestSpec';
import {
  ApprovePullRequestOptions,
  MergePullRequestOptions,
  PullRequestCommitsOptions,
  PullRequestFilesOptions
} from '../main/ets/repository/Ports';
import { PullRequestPolicy, PullRequestPolicyUpdate } from '../main/ets/model/PullRequestSettings';
import {
  PR_HEAD_MISMATCH_MESSAGE,
  PullRequestActionUnknownError,
  PullRequestApiRepository,
  PullRequestHeadMismatchError,
  PullRequestMergeBlockedError,
  PullRequestMergeHeadMismatchError,
  PullRequestWriteRejectedError
} from '../main/ets/repository/PullRequestRepository';

class RecordedRequest {
  readonly method: HttpMethod;
  readonly path: string;
  readonly query: string[];
  readonly body: string | undefined;
  readonly retryable: boolean;

  constructor(spec: RequestSpec) {
    this.method = spec.method;
    this.path = spec.path;
    this.query = spec.query.slice();
    this.body = spec.body;
    this.retryable = spec.retryable;
  }
}

class HttpStep {
  readonly body: string;
  readonly error: ApiError | undefined;

  constructor(body: string = '{}', error?: ApiError) {
    this.body = body;
    this.error = error;
  }
}

class SequenceHttp implements HttpPort {
  readonly steps: HttpStep[] = [];
  readonly requests: RecordedRequest[] = [];
  private cursor: number = 0;

  respond(body: string): SequenceHttp {
    this.steps.push(new HttpStep(body));
    return this;
  }

  fail(error: ApiError): SequenceHttp {
    this.steps.push(new HttpStep('{}', error));
    return this;
  }

  async request(spec: RequestSpec, cancel?: CancellationSignal): Promise<HttpResult> {
    this.requests.push(new RecordedRequest(spec));
    const step = this.steps[this.cursor];
    this.cursor++;
    if (step === undefined) {
      throw new ApiError(ApiErrorKind.Unknown, 0, 0, 'unexpected request', '', spec.path);
    }
    if (step.error !== undefined) {
      throw step.error;
    }
    return new HttpResult(step.body, 200, undefined, false);
  }
}

const REF: RepositoryItemRef = new RepositoryItemRef('owner', 'repo', 42);
const MERGEABLE_PULL_REQUEST: string = '{"number":42,"title":"Merge me","state":"open",' +
  '"user":{"login":"author"},"draft":false,"merged":false,"mergeable":true,' +
  '"can_merge_check":true,"head":{"sha":"head-a"},"base":{"sha":"base-a"},' +
  '"mergeable_state":{"state":true,"merged_by_user_passed":true,' +
  '"conflict_passed":true,"branch_missing_passed":true,"mr_state_passed":true,' +
  '"work_in_progress_passed":true,"resolve_discussion_passed":true,' +
  '"ci_state_passed":true,"merge_by_self_passed":true,' +
  '"approval_reviewers_required_passed":true,"approval_approvers_required_passed":true,' +
  '"approval_testers_required_passed":true}}';

function clientWithMockedAttempts(mocker: MockKit, attempts: SequenceHttp): HttpClient {
  const client = new HttpClient(new HttpConfig(100, 100, 4096, new BackoffPolicy(0, 0, 0)));
  const once = mocker.mockPrivateFunc(client, 'once');
  when(once)(ArgumentMatchers.any, ArgumentMatchers.any, ArgumentMatchers.any,
    ArgumentMatchers.any, ArgumentMatchers.any).afterAction((spec: RequestSpec): Promise<HttpResult> => {
      return attempts.request(spec);
    });
  return client;
}

export default function pullRequestRepositoryTest() {
  describe('PullRequestRepository', () => {
    it('maps_pull_request_detail_and_uses_verified_endpoint', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"number":42,"title":"Review module","body":"Details",' +
        '"state":"open","html_url":"https://atomgit.com/owner/repo/pulls/42",' +
        '"updated_at":"2026-11-18T09:00:00Z","user":{"login":"author"},' +
        '"draft":false,"merged":false,"merged_at":"","mergeable":true,' +
        '"can_merge_check":true,' +
        '"head":{"ref":"feature","sha":"head-a"},"base":{"ref":"main","sha":"base-a"},' +
        '"mergeable_state":{"state":true,"merged_by_user_passed":true,' +
        '"conflict_passed":true,"branch_missing_passed":true,"mr_state_passed":true,' +
        '"work_in_progress_passed":true,"resolve_discussion_passed":true,' +
        '"ci_state_passed":true,"merge_by_self_passed":true,' +
        '"approval_reviewers_required_passed":true,"approval_approvers_required_passed":true,' +
        '"approval_testers_required_passed":true},' +
        '"approval_reviewers":[{"login":"alice","name":"Alice","accept_status":"true"}]}');
      const repository = new PullRequestApiRepository(http, 'alice');
      return repository.pullRequest(REF).then((detail: PullRequestDetail) => {
        expect(http.requests[0].method).assertEqual(HttpMethod.GET);
        expect(http.requests[0].path).assertEqual('/repos/owner/repo/pulls/42');
        expect(detail.title).assertEqual('Review module');
        expect(detail.body).assertEqual('Details');
        expect(detail.state).assertEqual('open');
        expect(detail.headSha).assertEqual('head-a');
        expect(detail.baseSha).assertEqual('base-a');
        expect(detail.author).assertEqual('author');
        expect(detail.mergeable).assertTrue();
        expect(detail.draft).assertFalse();
        expect(detail.mergeCheck).assertEqual(MergeGateStatus.Passed);
        expect(detail.mergeState.overall).assertEqual(MergeGateStatus.Passed);
        expect(detail.mergeState.mergedByUser).assertEqual(MergeGateStatus.Passed);
        expect(detail.approvalReviewers[0].acceptStatus).assertEqual('true');
      });
    });

    it('maps_server_merge_permission_and_blocking_reason', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"number":42,"title":"Protected merge","state":"open",' +
        '"html_url":"https://atomgit.com/owner/repo/pulls/42","user":{"login":"author"},' +
        '"draft":false,"merged":false,"mergeable":true,"can_merge_check":false,' +
        '"head":{"sha":"head-a"},"base":{"sha":"base-a"},' +
        '"mergeable_state":{"state":false,"status_without_user_auth":false,' +
        '"merged_by_user_passed":false,"conflict_passed":true,' +
        '"branch_missing_passed":true,"mr_state_passed":true,' +
        '"work_in_progress_passed":true,"resolve_discussion_passed":false,' +
        '"ci_state_passed":true,"merge_by_self_passed":true,' +
        '"approval_reviewers_required_passed":true,' +
        '"approval_approvers_required_passed":true,' +
        '"approval_testers_required_passed":true,' +
        '"reason":{"merged_by_user_passed":"You do not have PUSH permission."}}}');
      const repository = new PullRequestApiRepository(http, 'reader');
      return repository.pullRequest(REF).then((detail: PullRequestDetail) => {
        expect(detail.mergeState.overall).assertEqual(MergeGateStatus.Failed);
        expect(detail.mergeState.mergedByUser).assertEqual(MergeGateStatus.Failed);
        expect(detail.mergeState.serverReason.indexOf('PUSH permission') >= 0).assertTrue();
      });
    });

    it('merges_the_expected_head_and_returns_readback_detail', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"number":42,"title":"Merge me","state":"open",' +
        '"html_url":"https://atomgit.com/owner/repo/pulls/42","user":{"login":"author"},' +
        '"draft":false,"merged":false,"mergeable":true,"can_merge_check":true,' +
        '"head":{"sha":"head-a"},"base":{"sha":"base-a"},' +
        '"mergeable_state":{"state":true,"merged_by_user_passed":true,' +
        '"conflict_passed":true,"branch_missing_passed":true,"mr_state_passed":true,' +
        '"work_in_progress_passed":true,"resolve_discussion_passed":true,' +
        '"ci_state_passed":true,"merge_by_self_passed":true,' +
        '"approval_reviewers_required_passed":true,' +
        '"approval_approvers_required_passed":true,' +
        '"approval_testers_required_passed":true}}');
      http.respond('{"sha":"merge-sha","merged":true,"message":"merged"}');
      http.respond('{"number":42,"title":"Merge me","state":"merged",' +
        '"html_url":"https://atomgit.com/owner/repo/pulls/42","user":{"login":"author"},' +
        '"draft":false,"merged":true,"merged_at":"2026-11-18T10:00:00Z",' +
        '"mergeable":true,"can_merge_check":true,"head":{"sha":"head-a"},' +
        '"base":{"sha":"base-a"},"mergeable_state":{"state":true,' +
        '"merged_by_user_passed":true,"conflict_passed":true,' +
        '"branch_missing_passed":true,"mr_state_passed":true,' +
        '"work_in_progress_passed":true,"resolve_discussion_passed":true,' +
        '"ci_state_passed":true,"merge_by_self_passed":true,' +
        '"approval_reviewers_required_passed":true,' +
        '"approval_approvers_required_passed":true,' +
        '"approval_testers_required_passed":true}}');
      const repository = new PullRequestApiRepository(http, 'owner');
      return repository.mergePullRequest(REF,
        new MergePullRequestOptions('head-a')).then((detail: PullRequestDetail) => {
          expect(http.requests.length).assertEqual(3);
          expect(http.requests[0].method).assertEqual(HttpMethod.GET);
          expect(http.requests[0].retryable).assertTrue();
          expect(http.requests[1].method).assertEqual(HttpMethod.PUT);
          expect(http.requests[1].path).assertEqual('/repos/owner/repo/pulls/42/merge');
          expect(http.requests[1].retryable).assertFalse();
          const mergeBody = http.requests[1].body ?? '';
          expect(mergeBody.indexOf('"merge_method"') < 0).assertTrue();
          expect(mergeBody.indexOf('"force_merge":false') >= 0).assertTrue();
          expect(http.requests[2].method).assertEqual(HttpMethod.GET);
          expect(http.requests[2].retryable).assertTrue();
          expect(detail.merged).assertTrue();
          expect(detail.state).assertEqual('merged');
        });
    });

    it('serializes_requested_merge_flags', 0, () => {
      const http = new SequenceHttp();
      http.respond(MERGEABLE_PULL_REQUEST);
      http.respond('{"sha":"merge-sha","merged":true}');
      http.respond('{"number":42,"title":"Merge me","state":"merged","merged":true,' +
        '"merged_at":"2026-11-18T10:00:00Z","head":{"sha":"head-a"},"base":{"sha":"base-a"},' +
        '"mergeable_state":{"state":true,"merged_by_user_passed":true,' +
        '"conflict_passed":true,"branch_missing_passed":true,"mr_state_passed":true,' +
        '"work_in_progress_passed":true,"resolve_discussion_passed":true,' +
        '"ci_state_passed":true,"merge_by_self_passed":true,' +
        '"approval_reviewers_required_passed":true,' +
        '"approval_approvers_required_passed":true,' +
        '"approval_testers_required_passed":true}}');
      const repository = new PullRequestApiRepository(http, 'owner');
      return repository.mergePullRequest(REF,
        new MergePullRequestOptions('head-a', 'merge', true, true))
        .then((detail: PullRequestDetail) => {
          expect(detail.merged).assertTrue();
          const body = http.requests[1].body ?? '';
          expect(body.indexOf('"merge_method":"merge"') >= 0).assertTrue();
          expect(body.indexOf('"force_merge":true') >= 0).assertTrue();
          expect(body.indexOf('"squash":true') >= 0).assertTrue();
        });
    });

    it('rejects_merge_confirmation_when_readback_head_changed', 0, () => {
      const http = new SequenceHttp();
      http.respond(MERGEABLE_PULL_REQUEST);
      http.respond('{"sha":"merge-sha","merged":true}');
      http.respond('{"number":42,"title":"Merge me","state":"merged","merged":true,' +
        '"merged_at":"2026-11-18T10:00:00Z","head":{"sha":"head-b"},"base":{"sha":"base-a"},' +
        '"mergeable_state":{"state":true,"merged_by_user_passed":true,' +
        '"conflict_passed":true,"branch_missing_passed":true,"mr_state_passed":true,' +
        '"work_in_progress_passed":true,"resolve_discussion_passed":true,' +
        '"ci_state_passed":true,"merge_by_self_passed":true,' +
        '"approval_reviewers_required_passed":true,' +
        '"approval_approvers_required_passed":true,' +
        '"approval_testers_required_passed":true}}');
      const repository = new PullRequestApiRepository(http, 'owner');
      return repository.mergePullRequest(REF, new MergePullRequestOptions('head-a')).then(() => {
        expect(false).assertTrue();
      }).catch((error: ESObject) => {
        expect(error instanceof PullRequestMergeHeadMismatchError).assertTrue();
        const mismatch = error as PullRequestMergeHeadMismatchError;
        expect(mismatch.expectedHeadSha).assertEqual('head-a');
        expect(mismatch.currentHeadSha).assertEqual('head-b');
      });
    });

    it('closes_with_patch_state_and_confirms_readback', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"number":42,"state":"closed"}');
      http.respond('{"number":42,"title":"Close me","state":"closed",' +
        '"html_url":"https://atomgit.com/owner/repo/pulls/42","user":{"login":"author"},' +
        '"draft":false,"merged":false,"mergeable":false,' +
        '"head":{"sha":"head-a"},"base":{"sha":"base-a"}}');
      const repository = new PullRequestApiRepository(http, 'author');
      return repository.closePullRequest(REF).then((detail: PullRequestDetail) => {
        expect(http.requests.length).assertEqual(2);
        expect(http.requests[0].method).assertEqual(HttpMethod.PATCH);
        expect(http.requests[0].path).assertEqual('/repos/owner/repo/pulls/42');
        expect(http.requests[0].retryable).assertFalse();
        expect((http.requests[0].body ?? '').indexOf('"state":"closed"') >= 0).assertTrue();
        expect(http.requests[1].method).assertEqual(HttpMethod.GET);
        expect(detail.state).assertEqual('closed');
      });
    });

    it('classifies_close_rejection_as_definite', 0, () => {
      const http = new SequenceHttp();
      http.fail(buildApiError(409,
        '{"error_code":409,"error_message":"You do not have permission to close this mr"}',
        '/pulls/42'));
      const repository = new PullRequestApiRepository(http, 'reader');
      return repository.closePullRequest(REF).then(() => {
        expect(false).assertTrue();
      }, (error: ESObject) => {
        expect(error instanceof PullRequestWriteRejectedError).assertTrue();
        expect((error as PullRequestWriteRejectedError).toUserMessage())
          .assertEqual('资源状态冲突，请刷新后重试');
      });
    });

    it('keeps_close_unknown_when_readback_is_still_open', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"state":"closed"}');
      http.respond(MERGEABLE_PULL_REQUEST);
      const repository = new PullRequestApiRepository(http, 'owner');
      return repository.closePullRequest(REF).then(() => {
        expect(false).assertTrue();
      }, (error: ESObject) => {
        expect(error instanceof PullRequestActionUnknownError).assertTrue();
        expect((error as PullRequestActionUnknownError).stage).assertEqual('confirm');
      });
    });

    it('maps_pull_request_commits_and_uses_verified_endpoint', 0, () => {
      const http = new SequenceHttp();
      http.respond('[{"sha":"abc1234567890",' +
        '"html_url":"https://atomgit.com/owner/repo/commit/abc1234567890",' +
        '"commit":{"message":"Fix bug\\n\\nbody","author":{"login":"alice",' +
        '"name":"Alice","date":"2026-12-08T10:00:00+08:00"}},' +
        '"author":{"login":"alice","name":"Alice"}}]');
      const repository = new PullRequestApiRepository(http, 'alice');
      return repository.pullRequestCommits(REF).then((commits: PullRequestCommit[]) => {
        expect(http.requests[0].method).assertEqual(HttpMethod.GET);
        expect(http.requests[0].path).assertEqual('/repos/owner/repo/pulls/42/commits');
        expect(http.requests[0].query.indexOf('page=1') >= 0).assertTrue();
        expect(http.requests[0].query.indexOf('per_page=100') >= 0).assertTrue();
        expect(commits.length).assertEqual(1);
        expect(commits[0].sha).assertEqual('abc1234567890');
        expect(commits[0].message).assertEqual('Fix bug\n\nbody');
        expect(commits[0].authorLogin).assertEqual('alice');
        expect(commits[0].authorName).assertEqual('Alice');
        expect(commits[0].committedAt).assertEqual('2026-12-08T10:00:00+08:00');
        expect(commits[0].htmlUrl)
          .assertEqual('https://atomgit.com/owner/repo/commit/abc1234567890');
      });
    });

    it('pages_pull_request_commits_up_to_the_client_cap', 0, () => {
      const http = new SequenceHttp();
      let firstPage = '[';
      for (let index = 1; index <= 100; index++) {
        firstPage += (index > 1 ? ',' : '') + '{"sha":"c' + index.toString() + '"}';
      }
      firstPage += ']';
      http.respond(firstPage);
      http.respond('[{"sha":"c101"}]');
      const repository = new PullRequestApiRepository(http, 'alice');
      return repository.pullRequestCommits(REF, new PullRequestCommitsOptions(101))
        .then((commits: PullRequestCommit[]) => {
          expect(http.requests.length).assertEqual(2);
          expect(http.requests[0].query.indexOf('page=1') >= 0).assertTrue();
          expect(http.requests[1].query.indexOf('page=2') >= 0).assertTrue();
          expect(commits.length).assertEqual(101);
        });
    });

    it('normalizes_opened_state_to_open', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"number":42,"title":"Just created","state":"opened",' +
        '"user":{"login":"author"},"draft":false,"merged":false,"mergeable":true,' +
        '"head":{"sha":"head-a"},"base":{"sha":"base-a"}}');
      const repository = new PullRequestApiRepository(http, 'author');
      return repository.pullRequest(REF).then((detail: PullRequestDetail) => {
        expect(detail.state).assertEqual('open');
      });
    });

    it('recognizes_atomgit_ff_and_rebase_merge_methods', 0, () => {
      const ffHttp = new SequenceHttp();
      ffHttp.respond('{"number":42,"state":"open","mergeable":true,' +
        '"head":{"sha":"head-a"},"base":{"sha":"base-a"},' +
        '"mergeable_state":{"merge_request_switch":{"merge_method":"ff"}}}');
      const rebaseHttp = new SequenceHttp();
      rebaseHttp.respond('{"number":42,"state":"open","mergeable":true,' +
        '"head":{"sha":"head-a"},"base":{"sha":"base-a"},' +
        '"mergeable_state":{"merge_request_switch":{"merge_method":"rebase_merge"}}}');
      return new PullRequestApiRepository(ffHttp, 'author').pullRequest(REF)
        .then((detail: PullRequestDetail) => {
          expect(detail.mergeMethod).assertEqual('ff');
          return new PullRequestApiRepository(rebaseHttp, 'author').pullRequest(REF);
        })
        .then((detail: PullRequestDetail) => {
          expect(detail.mergeMethod).assertEqual('rebase_merge');
        });
    });

    const transientKinds: ApiErrorKind[] = [ApiErrorKind.Network, ApiErrorKind.ServerError];
    for (const kind of transientKinds) {
      it('http_client_does_not_retry_merge_after_' + kind.toLowerCase() + '_before_409', 0, async () => {
        const status = kind === ApiErrorKind.Network ? 0 : 503;
        const initialFailure = new ApiError(kind, status, status, 'merge response lost', 'first', '/merge');
        const conflict = new ApiError(ApiErrorKind.Conflict, 409, 409, 'already merged', 'retry', '/merge');
        const attempts = new SequenceHttp();
        attempts.respond(MERGEABLE_PULL_REQUEST).fail(initialFailure).fail(conflict);
        const mocker = new MockKit();
        const client = clientWithMockedAttempts(mocker, attempts);
        try {
          const repository = new PullRequestApiRepository(client, 'owner');
          await repository.mergePullRequest(REF, new MergePullRequestOptions('head-a')).then(() => {
            expect(false).assertTrue();
          }, (error: ESObject) => {
            expect(error instanceof PullRequestActionUnknownError).assertTrue();
            expect(error instanceof PullRequestWriteRejectedError).assertFalse();
            const unknown = error as PullRequestActionUnknownError;
            expect(unknown.stage).assertEqual('write');
            expect(unknown.cause === initialFailure).assertTrue();
            expect(unknown.kind).assertEqual(kind);
            expect(unknown.status).assertEqual(status);
          });
          expect(attempts.requests.length).assertEqual(2);
          expect(attempts.requests[0].method).assertEqual(HttpMethod.GET);
          expect(attempts.requests[0].retryable).assertTrue();
          expect(attempts.requests[1].method).assertEqual(HttpMethod.PUT);
          expect(attempts.requests[1].path).assertEqual('/repos/owner/repo/pulls/42/merge');
          expect(attempts.requests[1].retryable).assertFalse();
        } finally {
          mocker.clear(client);
        }
      });

      it('http_client_keeps_default_put_retry_after_' + kind.toLowerCase() + '_before_409', 0, async () => {
        const status = kind === ApiErrorKind.Network ? 0 : 503;
        const initialFailure = new ApiError(kind, status, status, 'response lost', 'first', '/labels/1');
        const conflict = new ApiError(ApiErrorKind.Conflict, 409, 409, 'conflict', 'retry', '/labels/1');
        const attempts = new SequenceHttp();
        attempts.fail(initialFailure).fail(conflict);
        const mocker = new MockKit();
        const client = clientWithMockedAttempts(mocker, attempts);
        try {
          const spec = new RequestSpec(HttpMethod.PUT, '/repos/owner/repo/labels/1', [], false, true, '{}');
          await client.request(spec).then(() => {
            expect(false).assertTrue();
          }, (error: ESObject) => {
            expect(error === conflict).assertTrue();
          });
          expect(attempts.requests.length).assertEqual(2);
          expect(attempts.requests[0].retryable).assertTrue();
          expect(attempts.requests[1].retryable).assertTrue();
        } finally {
          mocker.clear(client);
        }
      });
    }

    it('rejects_merge_before_write_when_server_denies_permission', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"number":42,"title":"Protected merge","state":"open",' +
        '"html_url":"https://atomgit.com/owner/repo/pulls/42","user":{"login":"author"},' +
        '"draft":false,"merged":false,"mergeable":true,"can_merge_check":false,' +
        '"head":{"sha":"head-a"},"base":{"sha":"base-a"},' +
        '"mergeable_state":{"state":false,"merged_by_user_passed":false,' +
        '"conflict_passed":true,"branch_missing_passed":true,"mr_state_passed":true,' +
        '"work_in_progress_passed":true,"resolve_discussion_passed":true,' +
        '"ci_state_passed":true,"merge_by_self_passed":true,' +
        '"approval_reviewers_required_passed":true,' +
        '"approval_approvers_required_passed":true,' +
        '"approval_testers_required_passed":true,' +
        '"reason":{"merged_by_user_passed":"No PUSH permission."}}}');
      const repository = new PullRequestApiRepository(http, 'reader');
      return repository.mergePullRequest(REF,
        new MergePullRequestOptions('head-a')).then(() => {
          expect(false).assertTrue();
        }).catch((error: ESObject) => {
          expect(error instanceof PullRequestMergeBlockedError).assertTrue();
          expect((error as ApiError).message).assertEqual('Merge 检查尚未通过。');
          expect(http.requests.length).assertEqual(1);
        });
    });

    it('rejects_merge_when_the_reviewed_head_changed', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"number":42,"title":"Changed head","state":"open",' +
        '"html_url":"https://atomgit.com/owner/repo/pulls/42","user":{"login":"author"},' +
        '"draft":false,"merged":false,"mergeable":true,"can_merge_check":true,' +
        '"head":{"sha":"head-b"},"base":{"sha":"base-a"},' +
        '"mergeable_state":{"state":true,"merged_by_user_passed":true,' +
        '"conflict_passed":true,"branch_missing_passed":true,"mr_state_passed":true,' +
        '"work_in_progress_passed":true,"resolve_discussion_passed":true,' +
        '"ci_state_passed":true,"merge_by_self_passed":true,' +
        '"approval_reviewers_required_passed":true,' +
        '"approval_approvers_required_passed":true,' +
        '"approval_testers_required_passed":true}}');
      const repository = new PullRequestApiRepository(http, 'owner');
      return repository.mergePullRequest(REF,
        new MergePullRequestOptions('head-a')).then(() => {
          expect(false).assertTrue();
        }).catch((error: ESObject) => {
          expect(error instanceof PullRequestMergeHeadMismatchError).assertTrue();
          expect(http.requests.length).assertEqual(1);
        });
    });

    it('maps_comment_pages_including_nested_replies', 0, () => {
      const http = new SequenceHttp();
      http.respond('[{"id":1,"discussion_id":"d1","body":"Top","created_at":"2026-11-18T08:00:00Z",' +
        '"user":{"login":"bob"},"comment_type":"pr_comment","resolved":false,' +
        '"reply":[{"id":2,"body":"Reply","created_at":"2026-11-18T08:01:00Z","user":{"login":"alice"}}]},' +
        '{"id":3,"body":"Second","created_at":"2026-11-18T08:02:00Z","user":{"login":"carol"},' +
        '"comment_type":"diff_comment","resolved":true}]');
      const repository = new PullRequestApiRepository(http, 'alice');
      return repository.pullRequestComments(REF, new OffsetPageRequest(2, 2), 'pr_comment')
        .then((page) => {
          expect(http.requests[0].path).assertEqual('/repos/owner/repo/pulls/42/comments');
          expect(http.requests[0].query.indexOf('page=2') >= 0).assertTrue();
          expect(http.requests[0].query.indexOf('per_page=2') >= 0).assertTrue();
          expect(http.requests[0].query.indexOf('comment_type=pr_comment') >= 0).assertTrue();
          expect(page.items.length).assertEqual(3);
          expect(page.items[1].parentId).assertEqual('1');
          expect(page.items[1].author).assertEqual('alice');
          expect(page.items[2].resolved).assertTrue();
          expect(page.hasMore).assertTrue();
        });
    });

    it('posts_only_body_for_a_regular_comment', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"id":"c1","body":"Looks good"}');
      const repository = new PullRequestApiRepository(http, 'alice');
      return repository.addPullRequestComment(REF, 'Looks good').then(() => {
        expect(http.requests[0].method).assertEqual(HttpMethod.POST);
        expect(http.requests[0].path).assertEqual('/repos/owner/repo/pulls/42/comments');
        expect(http.requests[0].body).assertEqual('{"body":"Looks good"}');
      });
    });

    it('maps_file_states_and_enforces_max_files', 0, () => {
      const http = new SequenceHttp();
      http.respond('[{"sha":"a","filename":"src/a.ts","status":"modified","additions":3,"deletions":1,' +
        '"patch":{"diff":"@@ -1 +1 @@\\n-old\\n+new","old_path":"src/a.ts","new_path":"src/a.ts"}},' +
        '{"sha":"b","filename":"empty.txt","status":"modified","additions":0,"deletions":0},' +
        '{"sha":"c","filename":"logo.png","status":"binary","additions":0,"deletions":0},' +
        '{"sha":"d","filename":"new.go","status":"renamed","additions":0,"deletions":0,' +
        '"patch":{"old_path":"old.go","new_path":"new.go","renamed_file":true,' +
        '"added_lines":5,"removed_lines":3}},' +
        '{"sha":"e","filename":"large.bin","status":"added","too_large":true},' +
        '{"sha":"f","filename":"ignored.txt","status":"added"}]');
      const repository = new PullRequestApiRepository(http, 'alice');
      return repository.pullRequestFiles(REF, new PullRequestFilesOptions(5, 1000))
        .then((files: PullRequestFile[]) => {
          expect(files.length).assertEqual(5);
          expect(files[0].patch).assertEqual('@@ -1 +1 @@\n-old\n+new');
          expect(files[1].patch === undefined).assertTrue();
          expect(files[2].status).assertEqual('binary');
          expect(files[3].status).assertEqual('renamed');
          expect(files[3].oldPath).assertEqual('old.go');
          expect(files[3].additions).assertEqual(5);
          expect(files[3].deletions).assertEqual(3);
          expect(files[4].status).assertEqual('too_large');
          expect(files[4].tooLarge).assertTrue();
        });
    });

    it('clips_patch_to_max_patch_chars', 0, () => {
      const http = new SequenceHttp();
      http.respond('[{"filename":"a.ts","status":"modified","patch":{"diff":"@@ -1 +1 @@\\n-old-line\\n+new-line"}}]');
      const repository = new PullRequestApiRepository(http, 'alice');
      return repository.pullRequestFiles(REF, new PullRequestFilesOptions(1, 10)).then((files) => {
        expect(files[0].patch === undefined ? '' : files[0].patch).assertEqual('@@ -1 +1 @');
        expect(files[0].truncated).assertTrue();
      });
    });

    it('drops_non_unified_patch_text_instead_of_faking_diff', 0, () => {
      const http = new SequenceHttp();
      http.respond('[{"filename":"a.ts","status":"modified","patch":{"diff":"plain text, not a diff"}}]');
      const repository = new PullRequestApiRepository(http, 'alice');
      return repository.pullRequestFiles(REF).then((files) => {
        expect(files[0].patch === undefined).assertTrue();
      });
    });

    it('approves_verified_head_payload_and_confirms_readback', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"title":"PR","state":"open","head":{"sha":"head-a"},' +
        '"assignees":[{"login":"alice","accept":false}]}');
      http.respond('{"login":"alice","name":"Alice"}');
      http.respond('{}');
      http.respond('{"title":"PR","state":"open","head":{"sha":"head-a"},' +
        '"assignees":[{"login":"alice","accept":true}]}');
      const repository = new PullRequestApiRepository(http);
      return repository.approvePullRequest(REF,
        new ApprovePullRequestOptions(false, 'head-a')).then(() => {
        expect(http.requests.length).assertEqual(4);
        expect(http.requests[0].method).assertEqual(HttpMethod.GET);
        expect(http.requests[1].path).assertEqual('/user');
        expect(http.requests[2].method).assertEqual(HttpMethod.POST);
        expect(http.requests[2].path).assertEqual('/repos/owner/repo/pulls/42/review');
        expect(http.requests[2].body).assertEqual('{"force":false}');
        expect(http.requests[3].path).assertEqual('/repos/owner/repo/pulls/42');
      });
    });

    it('approves_with_the_requested_force_flag', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"title":"PR","state":"open","head":{"sha":"head-a"},' +
        '"assignees":[{"login":"alice","accept":false}]}');
      http.respond('{"login":"alice","name":"Alice"}');
      http.respond('{}');
      http.respond('{"title":"PR","state":"open","head":{"sha":"head-a"},' +
        '"assignees":[{"login":"alice","accept":true}]}');
      const repository = new PullRequestApiRepository(http);
      return repository.approvePullRequest(REF,
        new ApprovePullRequestOptions(true, 'head-a')).then(() => {
        expect(http.requests.length).assertEqual(4);
        expect(http.requests[2].path).assertEqual('/repos/owner/repo/pulls/42/review');
        expect(http.requests[2].body).assertEqual('{"force":true}');
      });
    });

    it('rejects_expected_head_mismatch_before_write', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"title":"PR","state":"open","head":{"sha":"head-b"}}');
      const repository = new PullRequestApiRepository(http, 'alice');
      return repository.approvePullRequest(REF,
        new ApprovePullRequestOptions(false, 'head-a')).then(() => {
        expect(false).assertTrue();
      }).catch((err: ESObject) => {
        expect(err instanceof PullRequestHeadMismatchError).assertTrue();
        expect((err as PullRequestHeadMismatchError).message).assertEqual(PR_HEAD_MISMATCH_MESSAGE);
        expect(http.requests.length).assertEqual(1);
        expect(http.requests[0].method).assertEqual(HttpMethod.GET);
      });
    });

    it('propagates_approval_write_api_error_unchanged', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"title":"PR","state":"open","head":{"sha":"head-a"},' +
        '"assignees":[{"login":"alice","accept":false}]}');
      const writeError = new ApiError(ApiErrorKind.Forbidden, 403, 403,
        'forbidden', 'trace-1', '/review');
      http.fail(writeError);
      const repository = new PullRequestApiRepository(http, 'alice');
      return repository.approvePullRequest(REF,
        new ApprovePullRequestOptions(false, 'head-a')).then(() => {
        expect(false).assertTrue();
      }).catch((err: ESObject) => {
        expect(err instanceof PullRequestWriteRejectedError).assertTrue();
        expect((err as PullRequestWriteRejectedError).cause === writeError).assertTrue();
        expect((err as ApiError).kind).assertEqual(ApiErrorKind.Forbidden);
      });
    });

    it('fails_when_approval_readback_does_not_confirm_current_user', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"title":"PR","state":"open","head":{"sha":"head-a"},' +
        '"assignees":[{"login":"alice","accept":false}]}');
      http.respond('{"login":"alice"}');
      http.respond('{}');
      http.respond('{"title":"PR","state":"open","head":{"sha":"head-a"},' +
        '"assignees":[{"login":"alice","accept":false}]}');
      const repository = new PullRequestApiRepository(http);
      return repository.approvePullRequest(REF,
        new ApprovePullRequestOptions(false, 'head-a')).then(() => {
        expect(false).assertTrue();
      }).catch((err: ESObject) => {
        expect(err instanceof ApiError).assertTrue();
        expect((err as ApiError).kind).assertEqual(ApiErrorKind.Conflict);
      });
    });

    it('normalizes_disabled_reviewer_requirements_and_keeps_them_disabled', 0, () => {
      const http = new SequenceHttp();
      const policyBody = '{"merge_request_setting":{"approval_required_reviewers_enable":false,' +
        '"approval_required_reviewers":2,"approval_required_approvers":1,' +
        '"approval_required_testers":0}}';
      http.respond(policyBody);
      http.respond(policyBody);
      const repository = new PullRequestApiRepository(http, 'owner');
      return repository.pullRequestPolicy('owner', 'repo').then((policy: PullRequestPolicy) => {
        expect(policy.requiredReviewers).assertEqual(0);
        expect(policy.requiredApprovers).assertEqual(1);
        expect(policy.reviewersEnabled()).assertFalse();
        return repository.updatePullRequestPolicy('owner', 'repo',
          new PullRequestPolicyUpdate(policy.requiredReviewers, policy.requiredApprovers, 1));
      }).then((saved: PullRequestPolicy) => {
        expect(http.requests.length).assertEqual(2);
        expect(http.requests[0].method).assertEqual(HttpMethod.GET);
        expect(http.requests[1].method).assertEqual(HttpMethod.PUT);
        const body = http.requests[1].body ?? '';
        expect(body.indexOf('"approval_required_reviewers_enable":false') >= 0).assertTrue();
        expect(body.indexOf('"approval_required_reviewers":0') >= 0).assertTrue();
        expect(body.indexOf('"approval_required_approvers":1') >= 0).assertTrue();
        expect(body.indexOf('"approval_required_testers":1') >= 0).assertTrue();
        expect(saved.requiredReviewers).assertEqual(0);
      });
    });

    it('maps_refs_assignees_merge_method_and_merged_at', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"number":42,"title":"Mapping","state":"open","merged":null,' +
        '"merged_at":"2026-11-18T10:00:00Z","mergeable":true,"can_merge_check":true,' +
        '"head":{"ref":"feature","sha":"head-a"},"base":{"ref":"main","sha":"base-a"},' +
        '"notes":7,' +
        '"assignees":[{"login":"alice","name":"Alice","accept":false,' +
        '"assignee":true,"code_owner":true}],' +
        '"mergeable_state":{"state":true,"merged_by_user_passed":true,' +
        '"merge_request_switch":{"merge_method":"squash"}}}');
      const repository = new PullRequestApiRepository(http, 'alice');
      return repository.pullRequest(REF).then((detail: PullRequestDetail) => {
        expect(detail.merged).assertTrue();
        expect(detail.headRef).assertEqual('feature');
        expect(detail.baseRef).assertEqual('main');
        expect(detail.commentCount).assertEqual(7);
        expect(detail.mergeMethod).assertEqual('squash');
        expect(detail.assignees.length).assertEqual(1);
        expect(detail.assignees[0].login).assertEqual('alice');
        expect(detail.assignees[0].codeOwner).assertTrue();
        expect(detail.assignees[0].acceptStatus).assertEqual('pending');
      });
    });

    it('blocks_merge_when_mergeable_state_is_missing', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"number":42,"title":"No gates","state":"open",' +
        '"user":{"login":"author"},"draft":false,"merged":false,"mergeable":true,' +
        '"can_merge_check":true,"head":{"sha":"head-a"},"base":{"sha":"base-a"}}');
      const repository = new PullRequestApiRepository(http, 'owner');
      return repository.mergePullRequest(REF,
        new MergePullRequestOptions('head-a')).then(() => {
          expect(false).assertTrue();
        }).catch((error: ESObject) => {
          expect(error instanceof PullRequestMergeBlockedError).assertTrue();
          expect(http.requests.length).assertEqual(1);
        });
    });

    it('blocks_merge_when_can_merge_check_is_missing', 0, () => {
      const http = new SequenceHttp();
      http.respond('{"number":42,"title":"No check","state":"open",' +
        '"user":{"login":"author"},"draft":false,"merged":false,"mergeable":true,' +
        '"head":{"sha":"head-a"},"base":{"sha":"base-a"},' +
        '"mergeable_state":{"state":true,"merged_by_user_passed":true}}');
      const repository = new PullRequestApiRepository(http, 'owner');
      return repository.mergePullRequest(REF,
        new MergePullRequestOptions('head-a')).then(() => {
          expect(false).assertTrue();
        }).catch((error: ESObject) => {
          expect(error instanceof PullRequestMergeBlockedError).assertTrue();
          expect(http.requests.length).assertEqual(1);
        });
    });
  });
}
