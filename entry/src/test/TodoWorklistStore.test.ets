import { describe, it, expect } from '@ohos/hypium';

import { ApiError, ApiErrorKind } from '../main/ets/common/ApiError';
import { CancellationSignal } from '../main/ets/common/Cancellation';
import { OffsetPageRequest, Page, PageRequest } from '../main/ets/common/Pager';
import { RepositoryItemKind, RepositoryItemRef } from '../main/ets/model/CollaborationEntities';
import { RepoSummary } from '../main/ets/model/Entities';
import {
  TodoFilter,
  TodoListItem,
  TodoListKind,
  TodoRelation
} from '../main/ets/model/TodoWorkbench';
import { PullRequestTodoScope, TodoWorkbenchRepository } from '../main/ets/repository/Ports';
import { LoadState } from '../main/ets/viewmodel/SessionStore';
import { TodoWorklistStore } from '../main/ets/viewmodel/TodoWorklistStore';

function item(kind: RepositoryItemKind, number: number, relation: TodoRelation,
  author: string = 'other', updatedAt: string = '2026-11-24T08:00:00Z'): TodoListItem {
  return new TodoListItem(kind, new RepositoryItemRef('owner', 'repo', number),
    'Item ' + number.toString(), 'open', updatedAt, [relation], author);
}

function page(items: TodoListItem[], request: PageRequest, hasMore: boolean = false):
  Page<TodoListItem> {
  const offset = request as OffsetPageRequest;
  return new Page<TodoListItem>(items, request, hasMore
    ? new OffsetPageRequest(offset.page + 1, offset.perPage) : undefined);
}

function repo(owner: string, name: string): RepoSummary {
  return new RepoSummary(1, owner, name, name, owner + '/' + name, '', '', 'main',
    false, false, 0, 0, 0);
}

class DeferredTodoPage {
  readonly promise: Promise<Page<TodoListItem>>;
  readonly started: Promise<void>;
  private resolvePage: (value: Page<TodoListItem>) => void = () => {};
  private rejectPage: (error: ApiError) => void = () => {};
  private notifyStarted: () => void = () => {};

  constructor() {
    this.promise = new Promise<Page<TodoListItem>>((resolve, reject) => {
      this.resolvePage = resolve;
      this.rejectPage = reject;
    });
    this.started = new Promise<void>((resolve) => {
      this.notifyStarted = resolve;
    });
  }

  wait(): Promise<Page<TodoListItem>> {
    this.notifyStarted();
    return this.promise;
  }

  resolve(value: Page<TodoListItem>): void {
    this.resolvePage(value);
  }

  reject(error: ApiError): void {
    this.rejectPage(error);
  }
}

class TodoRequest {
  readonly request: OffsetPageRequest;
  readonly cancel: CancellationSignal | undefined;

  constructor(request: PageRequest, cancel?: CancellationSignal) {
    this.request = request as OffsetPageRequest;
    this.cancel = cancel;
  }
}

type TodoResult = Page<TodoListItem> | ApiError | DeferredTodoPage;

class FakeTodoWorkbenchRepository implements TodoWorkbenchRepository {
  assignedIssueResults: TodoResult[] = [];
  createdIssueResults: TodoResult[] = [];
  assignedPullResults: TodoResult[] = [];
  reviewPullResults: TodoResult[] = [];
  approvalPullResults: TodoResult[] = [];
  createdPullResults: TodoResult[] = [];
  repositoryIssueResults: TodoResult[] = [];
  repositoryPullResults: TodoResult[] = [];
  repositoryCalls: string[] = [];
  requests: TodoRequest[] = [];
  activeRequests: number = 0;
  maxActiveRequests: number = 0;

  async assignedIssueItems(request: PageRequest,
    cancel?: CancellationSignal): Promise<Page<TodoListItem>> {
    return this.take(this.assignedIssueResults, request, cancel);
  }

  async createdIssueItems(request: PageRequest,
    cancel?: CancellationSignal): Promise<Page<TodoListItem>> {
    return this.take(this.createdIssueResults, request, cancel);
  }

  async pullRequestItems(scope: PullRequestTodoScope,
    request: PageRequest, cancel?: CancellationSignal): Promise<Page<TodoListItem>> {
    if (scope === PullRequestTodoScope.AssignedToMe) {
      return this.take(this.assignedPullResults, request, cancel);
    }
    if (scope === PullRequestTodoScope.NeedsReview) {
      return this.take(this.reviewPullResults, request, cancel);
    }
    if (scope === PullRequestTodoScope.NeedsApproval) {
      return this.take(this.approvalPullResults, request, cancel);
    }
    return this.take(this.createdPullResults, request, cancel);
  }

  async repositoryIssueItems(owner: string, repoName: string,
    request: PageRequest, cancel?: CancellationSignal): Promise<Page<TodoListItem>> {
    this.repositoryCalls.push('issue:' + owner + '/' + repoName);
    return this.take(this.repositoryIssueResults, request, cancel);
  }

  async repositoryPullRequestItems(owner: string, repoName: string,
    request: PageRequest, cancel?: CancellationSignal): Promise<Page<TodoListItem>> {
    this.repositoryCalls.push('pull:' + owner + '/' + repoName);
    return this.take(this.repositoryPullResults, request, cancel);
  }

  private async take(results: TodoResult[], request: PageRequest,
    cancel?: CancellationSignal): Promise<Page<TodoListItem>> {
    this.requests.push(new TodoRequest(request, cancel));
    this.activeRequests++;
    this.maxActiveRequests = Math.max(this.maxActiveRequests, this.activeRequests);
    try {
      const result = results.length > 0
        ? results.shift() as TodoResult : Page.empty<TodoListItem>(request);
      if (result instanceof ApiError) {
        throw result;
      }
      return result instanceof DeferredTodoPage ? await result.wait() : result;
    } finally {
      this.activeRequests--;
    }
  }
}

export default function todoWorklistStoreTest() {
  describe('TodoWorklistStore', () => {
    it('binds_cached_rows_to_the_current_account', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const first = new OffsetPageRequest(1, 10);
      data.assignedIssueResults.push(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)
      ], first));
      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', []);
      await store.loadIfNeeded();
      expect(store.items.length).assertEqual(1);
      store.bindAccount('account-a', 'me');
      expect(store.items.length).assertEqual(1);
      store.bindAccount('account-b', 'other');
      expect(store.items.length).assertEqual(0);
      expect(store.state).assertEqual(LoadState.Idle);
      expect(store.filter).assertEqual(TodoFilter.All);
    });

    it('merges_sources_deduplicates_and_excludes_own_owned_project_items', 0, () => {
      const data = new FakeTodoWorkbenchRepository();
      const assigned = item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned, 'other',
        '2026-11-24T09:00:00Z');
      const created = item(RepositoryItemKind.Issue, 2, TodoRelation.CreatedByMe, 'me',
        '2026-11-24T08:00:00Z');
      const ownOwnedProject = item(RepositoryItemKind.Issue, 3, TodoRelation.OwnedProject,
        'me', '2026-11-24T10:00:00Z');
      const duplicate = item(RepositoryItemKind.Issue, 1, TodoRelation.OwnedProject,
        'other', '2026-11-24T09:30:00Z');
      const otherOwnedProject = item(RepositoryItemKind.Issue, 4, TodoRelation.OwnedProject,
        'other', '2026-11-24T07:00:00Z');
      data.assignedIssueResults.push(page([assigned], new OffsetPageRequest()));
      data.createdIssueResults.push(page([created], new OffsetPageRequest()));
      data.repositoryIssueResults.push(page([ownOwnedProject, duplicate, otherOwnedProject],
        new OffsetPageRequest()));

      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', [repo('me', 'owned'), repo('org', 'other')]);
      return store.loadIfNeeded().then(() => {
        expect(store.items.length).assertEqual(3);
        expect(store.items[0].ref.number).assertEqual(1);
        expect(store.items[0].relations.length).assertEqual(2);
        expect(store.items.some((entry: TodoListItem) => entry.ref.number === 3)).assertFalse();
        expect(data.repositoryCalls.length).assertEqual(1);
        expect(data.repositoryCalls[0]).assertEqual('issue:me/owned');
        expect(store.ownedRepoCount).assertEqual(1);
      });
    });

    it('projects_pull_request_relations_and_merges_review_reasons', 0, () => {
      const data = new FakeTodoWorkbenchRepository();
      const assigned = item(RepositoryItemKind.PullRequest, 1, TodoRelation.Assigned,
        'other', '2026-11-24T09:00:00Z');
      const review = item(RepositoryItemKind.PullRequest, 2, TodoRelation.ReviewRequested,
        'other', '2026-11-24T10:00:00Z');
      const approval = item(RepositoryItemKind.PullRequest, 2, TodoRelation.ApprovalRequested,
        'other', '2026-11-24T10:30:00Z');
      const created = item(RepositoryItemKind.PullRequest, 3, TodoRelation.CreatedByMe,
        'me', '2026-11-24T08:00:00Z');
      const owned = item(RepositoryItemKind.PullRequest, 4, TodoRelation.OwnedProject,
        'other', '2026-11-24T07:00:00Z');
      const ownOwned = item(RepositoryItemKind.PullRequest, 5, TodoRelation.OwnedProject,
        'me', '2026-11-24T06:00:00Z');
      data.assignedPullResults.push(page([assigned], new OffsetPageRequest()),
        page([assigned], new OffsetPageRequest()));
      data.reviewPullResults.push(page([review], new OffsetPageRequest()),
        page([review], new OffsetPageRequest()));
      data.approvalPullResults.push(page([approval], new OffsetPageRequest()),
        page([approval], new OffsetPageRequest()));
      data.createdPullResults.push(page([created], new OffsetPageRequest()),
        page([created], new OffsetPageRequest()));
      data.repositoryPullResults.push(page([owned, ownOwned], new OffsetPageRequest()),
        page([owned, ownOwned], new OffsetPageRequest()));

      const store = new TodoWorklistStore(data, TodoListKind.PullRequests);
      store.initialize('account-a', 'me', [repo('me', 'owned')]);
      return store.loadIfNeeded()
        .then(() => {
          expect(store.items.length).assertEqual(4);
          return store.selectFilter(TodoFilter.ToReview);
        })
        .then(() => {
          expect(store.items.length).assertEqual(1);
          expect(store.items[0].ref.number).assertEqual(2);
          expect(store.items[0].relations.length).assertEqual(2);
          return store.selectFilter(TodoFilter.ToApprove);
        })
        .then(() => {
          expect(store.items.length).assertEqual(1);
          expect(store.items[0].ref.number).assertEqual(2);
          return store.selectFilter(TodoFilter.Assigned);
        })
        .then(() => {
          expect(store.items[0].ref.number).assertEqual(1);
          return store.selectFilter(TodoFilter.CreatedByMe);
        })
        .then(() => {
          expect(store.items[0].ref.number).assertEqual(3);
          return store.selectFilter(TodoFilter.OwnedProjects);
        })
        .then(() => {
          expect(store.items.length).assertEqual(1);
          expect(store.items[0].ref.number).assertEqual(4);
        });
    });

    it('refreshes_loaded_sources_when_switching_filters', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const first = new OffsetPageRequest(1, 10);
      const review = item(RepositoryItemKind.PullRequest, 1, TodoRelation.ReviewRequested);
      const reviewWithNewItem = item(RepositoryItemKind.PullRequest, 2,
        TodoRelation.ReviewRequested);
      const approval = item(RepositoryItemKind.PullRequest, 3, TodoRelation.ApprovalRequested);
      data.reviewPullResults.push(page([review], first), page([review, reviewWithNewItem], first));
      data.approvalPullResults.push(page([approval], first));

      const store = new TodoWorklistStore(data, TodoListKind.PullRequests);
      store.initialize('account-a', 'me', []);
      await store.selectFilter(TodoFilter.ToReview);
      expect(store.items.length).assertEqual(1);
      expect(data.requests.length).assertEqual(1);
      await store.selectFilter(TodoFilter.ToReview);
      expect(data.requests.length).assertEqual(1);
      await store.selectFilter(TodoFilter.ToApprove);
      expect(data.requests.length).assertEqual(2);
      expect(store.items[0].ref.number).assertEqual(3);
      await store.selectFilter(TodoFilter.ToReview);
      expect(data.requests.length).assertEqual(3);
      expect(store.items.length).assertEqual(2);
    });

    it('keeps_loaded_items_when_one_source_fails', 0, () => {
      const data = new FakeTodoWorkbenchRepository();
      data.assignedIssueResults.push(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)
      ], new OffsetPageRequest()));
      data.createdIssueResults.push(new ApiError(ApiErrorKind.Network, 0, 0, 'offline',
        '', '/user/issues'));
      data.repositoryIssueResults.push(page([
        item(RepositoryItemKind.Issue, 2, TodoRelation.OwnedProject)
      ], new OffsetPageRequest()));

      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', [repo('me', 'owned')]);
      return store.loadIfNeeded().then(() => {
        expect(store.items.length).assertEqual(2);
        expect(store.state).assertEqual(LoadState.Ready);
        expect(store.partialErrorMessage.length > 0).assertTrue();
        expect(store.failedSourceCount()).assertEqual(1);
      });
    });

    it('reports_error_when_every_active_source_fails', 0, () => {
      const data = new FakeTodoWorkbenchRepository();
      const failure = new ApiError(ApiErrorKind.ServerError, 500, 0, 'server',
        '', '/user/issues');
      data.assignedIssueResults.push(failure);
      data.createdIssueResults.push(failure);
      data.repositoryIssueResults.push(failure);

      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', [repo('me', 'owned')]);
      return store.loadIfNeeded().then(() => {
        expect(store.items.length).assertEqual(0);
        expect(store.state).assertEqual(LoadState.Error);
        expect(store.errorMessage.length > 0).assertTrue();
      });
    });

    it('loads_more_without_duplicating_items', 0, () => {
      const data = new FakeTodoWorkbenchRepository();
      data.assignedIssueResults.push(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)
      ], new OffsetPageRequest(), true));
      data.assignedIssueResults.push(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned),
        item(RepositoryItemKind.Issue, 2, TodoRelation.Assigned, 'other',
          '2026-11-24T09:00:00Z')
      ], new OffsetPageRequest(2, 10)));
      data.createdIssueResults.push(page([], new OffsetPageRequest()));

      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', []);
      return store.loadIfNeeded()
        .then(() => store.loadMore())
        .then(() => {
          expect(store.items.length).assertEqual(2);
          expect(store.items[0].ref.number).assertEqual(2);
          expect(store.hasMore).assertFalse();
        });
    });

    it('refresh_preempts_paging_and_ignores_its_late_result_and_cleanup', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const first = new OffsetPageRequest(1, 10);
      const second = new OffsetPageRequest(2, 10);
      const stalePage = new DeferredTodoPage();
      const currentPage = new DeferredTodoPage();
      data.assignedIssueResults.push(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)
      ], first, true), stalePage, page([
        item(RepositoryItemKind.Issue, 3, TodoRelation.Assigned)
      ], first, true), currentPage);
      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', []);
      await store.loadIfNeeded();

      const staleLoad = store.loadMore();
      expect(data.requests[2].request.page).assertEqual(2);
      const refresh = store.refresh();
      expect(data.requests[2].cancel?.isCanceled()).assertTrue();
      expect(data.requests[3].request.page).assertEqual(1);
      expect(store.loadingMore).assertFalse();
      await refresh;
      expect(store.items[0].ref.number).assertEqual(3);

      const currentLoad = store.loadMore();
      expect(data.requests[5].request.page).assertEqual(2);
      stalePage.resolve(page([
        item(RepositoryItemKind.Issue, 2, TodoRelation.Assigned)
      ], second));
      await staleLoad;
      expect(store.items.length).assertEqual(1);
      expect(store.items[0].ref.number).assertEqual(3);
      expect(store.loadingMore).assertTrue();
      expect(data.requests[5].cancel?.isCanceled()).assertFalse();
      await store.loadMore();
      expect(data.requests.length).assertEqual(6);

      currentPage.resolve(page([
        item(RepositoryItemKind.Issue, 4, TodoRelation.Assigned)
      ], second));
      await currentLoad;
      expect(store.items.length).assertEqual(2);
      expect(store.items.some((entry: TodoListItem) => entry.ref.number === 2)).assertFalse();
      expect(store.loadingMore).assertFalse();
      expect(store.hasMore).assertFalse();
    });

    it('refresh_cancels_initial_reads_and_stops_their_queued_sources', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const first = new OffsetPageRequest(1, 10);
      const staleAssigned = new DeferredTodoPage();
      const staleCreated = new DeferredTodoPage();
      const currentAssigned = new DeferredTodoPage();
      const currentCreated = new DeferredTodoPage();
      data.assignedIssueResults.push(staleAssigned, currentAssigned);
      data.createdIssueResults.push(staleCreated, currentCreated);
      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', [repo('me', 'owned')]);
      const staleLoad = store.loadIfNeeded();
      const currentLoad = store.refresh();
      expect(data.requests.length).assertEqual(4);
      expect(data.requests[0].cancel?.isCanceled()).assertTrue();
      expect(data.requests[1].cancel?.isCanceled()).assertTrue();

      staleAssigned.resolve(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)
      ], first));
      staleCreated.reject(new ApiError(ApiErrorKind.Network, 0, 0, 'offline',
        '', '/user/issues'));
      await staleLoad;
      expect(store.refreshing).assertTrue();
      expect(store.items.length).assertEqual(0);
      expect(store.errorMessage).assertEqual('');
      expect(store.partialErrorMessage).assertEqual('');
      expect(data.repositoryCalls.length).assertEqual(0);
      await store.loadIfNeeded();
      expect(data.requests.length).assertEqual(4);

      currentAssigned.resolve(page([
        item(RepositoryItemKind.Issue, 2, TodoRelation.Assigned)
      ], first));
      currentCreated.resolve(page([], first));
      await currentLoad;
      expect(data.repositoryCalls.length).assertEqual(1);
      expect(store.items.length).assertEqual(1);
      expect(store.items[0].ref.number).assertEqual(2);
      expect(store.state).assertEqual(LoadState.Ready);
      expect(store.refreshing).assertFalse();
    });

    it('reloads_after_canceled_refresh_settles_and_can_continue_paging', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const first = new OffsetPageRequest(1, 10);
      const interruptedAssigned = new DeferredTodoPage();
      const interruptedCreated = new DeferredTodoPage();
      data.assignedIssueResults.push(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)
      ], first, true), interruptedAssigned, page([
        item(RepositoryItemKind.Issue, 3, TodoRelation.Assigned)
      ], first, true), page([
        item(RepositoryItemKind.Issue, 4, TodoRelation.Assigned)
      ], new OffsetPageRequest(2, 10)));
      data.createdIssueResults.push(page([], first), interruptedCreated);
      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', []);
      await store.loadIfNeeded();
      const interrupted = store.refresh();
      store.cancelPending();
      expect(store.refreshing).assertFalse();
      expect(store.items[0].ref.number).assertEqual(1);
      expect(data.requests[2].cancel?.isCanceled()).assertTrue();
      expect(data.requests[3].cancel?.isCanceled()).assertTrue();

      interruptedAssigned.resolve(page([
        item(RepositoryItemKind.Issue, 2, TodoRelation.Assigned)
      ], first));
      interruptedCreated.resolve(page([], first));
      await interrupted;
      store.initialize('account-a', 'me', []);
      await store.loadIfNeeded();
      expect(data.requests.length).assertEqual(6);
      expect(data.requests[4].request.page).assertEqual(1);
      expect(store.items[0].ref.number).assertEqual(3);
      expect(store.hasMore).assertTrue();
      await store.loadMore();
      expect(data.requests[6].request.page).assertEqual(2);
      expect(store.items.length).assertEqual(2);
      expect(store.items.some((entry: TodoListItem) => entry.ref.number === 4)).assertTrue();
      expect(store.hasMore).assertFalse();
      expect(store.state).assertEqual(LoadState.Ready);
    });

    it('does_not_reuse_canceled_account_refresh_or_finish_its_replacement', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const first = new OffsetPageRequest(1, 10);
      const staleAssigned = new DeferredTodoPage();
      const staleCreated = new DeferredTodoPage();
      const currentAssigned = new DeferredTodoPage();
      const currentCreated = new DeferredTodoPage();
      data.assignedIssueResults.push(staleAssigned, currentAssigned);
      data.createdIssueResults.push(staleCreated, currentCreated);
      const store = new TodoWorklistStore(data, TodoListKind.Issues, 2500, () => 1000);
      store.initialize('account-a', 'me', []);
      const staleRefresh = store.refreshForAccount('account-a');
      expect(store.refreshForAccount('account-a') === staleRefresh).assertTrue();
      store.cancelPending();
      const currentRefresh = store.refreshForAccount('account-a');
      expect(currentRefresh === staleRefresh).assertFalse();
      expect(data.requests.length).assertEqual(4);

      staleAssigned.resolve(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)
      ], first));
      staleCreated.reject(new ApiError(ApiErrorKind.Network, 0, 0, 'offline',
        '', '/user/issues'));
      expect(await staleRefresh).assertFalse();
      expect(store.refreshing).assertTrue();
      expect(store.items.length).assertEqual(0);
      expect(store.refreshForAccount('account-a') === currentRefresh).assertTrue();
      expect(data.requests[2].cancel?.isCanceled()).assertFalse();
      expect(data.requests[3].cancel?.isCanceled()).assertFalse();

      currentAssigned.resolve(page([
        item(RepositoryItemKind.Issue, 2, TodoRelation.Assigned)
      ], first));
      currentCreated.resolve(page([], first));
      expect(await currentRefresh).assertTrue();
      expect(store.items[0].ref.number).assertEqual(2);
      expect(store.refreshing).assertFalse();
      expect(store.partialErrorMessage).assertEqual('');
      expect(await store.refreshForAccount('account-a')).assertFalse();
      store.cancelPending();
      await store.loadIfNeeded();
      expect(data.requests.length).assertEqual(4);
    });

    it('stale_account_refresh_does_not_update_the_new_sessions_refresh_time', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const first = new OffsetPageRequest(1, 10);
      const staleAssigned = new DeferredTodoPage();
      const staleCreated = new DeferredTodoPage();
      data.assignedIssueResults.push(staleAssigned, page([
        item(RepositoryItemKind.Issue, 2, TodoRelation.Assigned)
      ], first), page([
        item(RepositoryItemKind.Issue, 3, TodoRelation.Assigned)
      ], first));
      data.createdIssueResults.push(staleCreated);
      let now = 1000;
      const store = new TodoWorklistStore(data, TodoListKind.Issues, 2500, () => now);
      store.initialize('account-a', 'me', []);
      const staleRefresh = store.refreshForAccount('account-a');
      store.initialize('account-b', 'other', []);
      expect(data.requests[0].cancel?.isCanceled()).assertTrue();
      expect(data.requests[1].cancel?.isCanceled()).assertTrue();
      expect(await store.refreshForAccount('account-b')).assertTrue();
      now += 3000;

      staleAssigned.resolve(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)
      ], first));
      staleCreated.resolve(page([], first));
      expect(await staleRefresh).assertFalse();
      expect(store.items[0].ref.number).assertEqual(2);
      expect(await store.refreshForAccount('account-b')).assertTrue();
      expect(store.items[0].ref.number).assertEqual(3);
      expect(data.requests.length).assertEqual(6);
    });

    it('blocks_pagination_while_filter_reset_is_in_flight', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const first = new OffsetPageRequest(1, 10);
      const assigned1 = item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned);
      const created1 = item(RepositoryItemKind.Issue, 2, TodoRelation.CreatedByMe, 'me');
      const owned1 = item(RepositoryItemKind.Issue, 3, TodoRelation.OwnedProject);
      data.assignedIssueResults.push(page([assigned1], first, true),
        page([assigned1], first, true));
      data.createdIssueResults.push(page([created1], first, true));
      data.repositoryIssueResults.push(page([owned1], first, true));
      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', [repo('me', 'owned')]);
      await store.loadIfNeeded();
      expect(data.requests.length).assertEqual(3);
      await store.selectFilter(TodoFilter.Assigned);
      expect(data.requests.length).assertEqual(4);
      expect(store.items.length).assertEqual(1);
      const assignedReset = new DeferredTodoPage();
      const createdReset = new DeferredTodoPage();
      const ownedReset = new DeferredTodoPage();
      data.assignedIssueResults.push(assignedReset);
      data.createdIssueResults.push(createdReset);
      data.repositoryIssueResults.push(ownedReset);
      const switching = store.selectFilter(TodoFilter.All);
      expect(data.requests.length).assertEqual(6);
      expect(data.requests[4].request.page).assertEqual(1);
      expect(data.requests[5].request.page).assertEqual(1);
      await store.loadMore();
      expect(data.requests.length).assertEqual(6);
      assignedReset.resolve(page([assigned1], first, true));
      createdReset.resolve(page([created1], first, true));
      await ownedReset.started;
      expect(data.requests.length).assertEqual(7);
      expect(data.requests[6].request.page).assertEqual(1);
      ownedReset.resolve(page([owned1], first, false));
      await switching;
      expect(store.items.length).assertEqual(3);
      expect(store.state).assertEqual(LoadState.Ready);
      expect(store.hasMore).assertTrue();
    });

    it('keeps_the_filter_when_owned_repository_discovery_changes', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const first = new OffsetPageRequest(1, 10);
      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', []);
      await store.selectFilter(TodoFilter.OwnedProjects);
      data.repositoryIssueResults.push(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.OwnedProject)
      ], first));
      store.initialize('account-a', 'me', [repo('me', 'first'), repo('org', 'other')]);
      expect(store.filter).assertEqual(TodoFilter.OwnedProjects);
      await store.loadIfNeeded();
      expect(data.requests.length).assertEqual(1);
      expect(store.items[0].ref.number).assertEqual(1);

      data.repositoryIssueResults.push(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.OwnedProject)
      ], first), page([
        item(RepositoryItemKind.Issue, 2, TodoRelation.OwnedProject)
      ], first));
      store.initialize('account-a', 'me', [repo('me', 'first'), repo('me', 'second')]);
      expect(store.filter).assertEqual(TodoFilter.OwnedProjects);
      await store.loadIfNeeded();
      expect(store.ownedRepoCount).assertEqual(2);
      expect(store.items.length).assertEqual(2);
      expect(data.requests.length).assertEqual(3);
      expect(data.repositoryCalls[2]).assertEqual('issue:me/second');

      store.initialize('account-b', 'me', [repo('me', 'first')]);
      expect(store.filter).assertEqual(TodoFilter.All);
      await store.selectFilter(TodoFilter.CreatedByMe);
      store.initialize('account-b', 'other', []);
      expect(store.filter).assertEqual(TodoFilter.All);
      expect(store.items.length).assertEqual(0);
    });

    it('keeps_a_failed_sources_old_rows_during_refresh', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const first = new OffsetPageRequest(1, 10);
      data.assignedIssueResults.push(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)
      ], first), new ApiError(ApiErrorKind.Network, 0, 0, 'offline', '', '/user/issues'));
      data.createdIssueResults.push(page([
        item(RepositoryItemKind.Issue, 2, TodoRelation.CreatedByMe)
      ], first), page([
        item(RepositoryItemKind.Issue, 3, TodoRelation.CreatedByMe)
      ], first));
      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', []);
      await store.loadIfNeeded();
      await store.refresh();
      expect(store.items.length).assertEqual(2);
      expect(store.items[0].ref.number).assertEqual(1);
      expect(store.items[1].ref.number).assertEqual(3);
      expect(store.failedSourceCount()).assertEqual(1);
      expect(store.partialErrorMessage.length > 0).assertTrue();
      expect(store.state).assertEqual(LoadState.Ready);
    });

    it('limits_refresh_source_batches_to_two_concurrent_requests', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const first = new OffsetPageRequest(1, 10);
      const assigned = new DeferredTodoPage();
      const created = new DeferredTodoPage();
      const firstRepo = new DeferredTodoPage();
      const secondRepo = new DeferredTodoPage();
      const thirdRepo = new DeferredTodoPage();
      data.assignedIssueResults.push(assigned);
      data.createdIssueResults.push(created);
      data.repositoryIssueResults.push(firstRepo, secondRepo, thirdRepo);
      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', [
        repo('me', 'first'), repo('me', 'second'), repo('me', 'third')
      ]);
      const refresh = store.refresh();
      expect(data.requests.length).assertEqual(2);
      expect(data.maxActiveRequests).assertEqual(2);
      assigned.resolve(page([], first));
      await assigned.promise;
      expect(data.requests.length).assertEqual(2);
      created.resolve(page([], first));
      await firstRepo.started;
      expect(data.requests.length).assertEqual(4);
      expect(data.activeRequests).assertEqual(2);
      firstRepo.resolve(page([], first));
      secondRepo.resolve(page([], first));
      await thirdRepo.started;
      expect(data.requests.length).assertEqual(5);
      expect(data.activeRequests).assertEqual(1);
      thirdRepo.resolve(page([], first));
      await refresh;
      expect(data.activeRequests).assertEqual(0);
      expect(data.maxActiveRequests).assertEqual(2);
      expect(store.state).assertEqual(LoadState.Ready);
      expect(store.refreshing).assertFalse();
    });

    it('coalesces_refresh_for_the_current_account', 0, () => {
      const data = new FakeTodoWorkbenchRepository();
      data.assignedIssueResults.push(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)
      ], new OffsetPageRequest()));
      data.createdIssueResults.push(page([], new OffsetPageRequest()));
      data.assignedIssueResults.push(page([
        item(RepositoryItemKind.Issue, 2, TodoRelation.Assigned)
      ], new OffsetPageRequest()));
      data.createdIssueResults.push(page([], new OffsetPageRequest()));
      let now = 1000;
      const store = new TodoWorklistStore(data, TodoListKind.Issues, 2500, () => now);
      store.initialize('account-a', 'me', []);
      return store.loadIfNeeded()
        .then(() => store.refreshForAccount('account-a'))
        .then((refreshed: boolean) => {
          expect(refreshed).assertTrue();
          expect(store.items[0].ref.number).assertEqual(2);
          return store.refreshForAccount('account-a');
        })
        .then((refreshed: boolean) => {
          expect(refreshed).assertFalse();
          now += 3000;
          return store.refreshForAccount('account-b');
        })
        .then((refreshed: boolean) => {
          expect(refreshed).assertFalse();
        });
    });

    it('reports_no_continuation_when_a_source_fails_to_load', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      data.assignedIssueResults.push(page([], new OffsetPageRequest()));
      data.createdIssueResults.push(new ApiError(ApiErrorKind.Network, 0, 0, 'offline',
        '', '/user/issues'));
      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', []);
      await store.loadIfNeeded();
      expect(store.partialErrorMessage.length > 0).assertTrue();
      expect(store.hasMore).assertFalse();
      await store.loadMore();
      expect(data.requests.length).assertEqual(2);
    });

    it('failed_refresh_keeps_rows_and_disables_dead_continuation', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const first = new OffsetPageRequest(1, 10);
      data.assignedIssueResults.push(
        page([item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)], first, true),
        new ApiError(ApiErrorKind.Network, 0, 0, 'offline', '', '/user/issues'),
        page([
          item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned),
          item(RepositoryItemKind.Issue, 2, TodoRelation.Assigned)
        ], first));
      data.createdIssueResults.push(page([], first), page([], first), page([], first));
      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', []);
      await store.loadIfNeeded();
      expect(store.hasMore).assertTrue();
      await store.refresh();
      expect(store.items.length).assertEqual(1);
      expect(store.partialErrorMessage.length > 0).assertTrue();
      expect(store.hasMore).assertFalse();
      await store.loadMore();
      expect(data.requests.length).assertEqual(4);
      await store.refresh();
      expect(store.items.length).assertEqual(2);
      expect(store.partialErrorMessage).assertEqual('');
    });

    it('clears_partial_failure_when_switching_to_a_filter_without_sources', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      data.assignedIssueResults.push(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)
      ], new OffsetPageRequest()));
      data.createdIssueResults.push(new ApiError(ApiErrorKind.Network, 0, 0, 'offline',
        '', '/user/issues'));
      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', []);
      await store.loadIfNeeded();
      expect(store.partialErrorMessage.length > 0).assertTrue();
      await store.selectFilter(TodoFilter.OwnedProjects);
      expect(store.state).assertEqual(LoadState.Ready);
      expect(store.errorMessage).assertEqual('');
      expect(store.partialErrorMessage).assertEqual('');
      expect(store.items.length).assertEqual(0);
      expect(store.hasMore).assertFalse();
    });

    it('shows_loading_state_when_retrying_an_empty_error_list', 0, async () => {
      const data = new FakeTodoWorkbenchRepository();
      const failure = new ApiError(ApiErrorKind.ServerError, 500, 0, 'server',
        '', '/user/issues');
      data.assignedIssueResults.push(failure);
      data.createdIssueResults.push(failure);
      const retryAssigned = new DeferredTodoPage();
      const retryCreated = new DeferredTodoPage();
      data.assignedIssueResults.push(retryAssigned);
      data.createdIssueResults.push(retryCreated);
      const store = new TodoWorklistStore(data, TodoListKind.Issues);
      store.initialize('account-a', 'me', []);
      await store.loadIfNeeded();
      expect(store.state).assertEqual(LoadState.Error);
      const retry = store.refresh();
      expect(store.state).assertEqual(LoadState.Loading);
      retryAssigned.resolve(page([
        item(RepositoryItemKind.Issue, 1, TodoRelation.Assigned)
      ], new OffsetPageRequest()));
      retryCreated.resolve(page([], new OffsetPageRequest()));
      await retry;
      expect(store.state).assertEqual(LoadState.Ready);
      expect(store.items.length).assertEqual(1);
    });
  });
}
