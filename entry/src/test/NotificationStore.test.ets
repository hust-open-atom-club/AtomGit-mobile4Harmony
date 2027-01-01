import { describe, it, expect } from '@ohos/hypium';

import { ApiError, ApiErrorKind } from '../main/ets/common/ApiError';
import { CancellationSignal } from '../main/ets/common/Cancellation';
import { OffsetPageRequest, Page, PageRequest } from '../main/ets/common/Pager';
import { NotificationItem, RepositoryItemKind, RepositoryItemRef } from '../main/ets/model/CollaborationEntities';
import { RepoSummary } from '../main/ets/model/Entities';
import { NotificationRepository } from '../main/ets/repository/Ports';
import { NotificationFilter, NotificationStore } from '../main/ets/viewmodel/NotificationStore';

function repoSummary(owner: string, name: string): RepoSummary {
  return new RepoSummary(1, owner, name, name, owner + '/' + name, '', '', 'main',
    false, false, 0, 0, 0);
}

function item(id: string, repository: string, unread: boolean, updatedAt: string): NotificationItem {
  const slash = repository.indexOf('/');
  return new NotificationItem(id, repository, 'merge_requests_open', 'title-' + id, unread, updatedAt,
    new RepositoryItemRef(repository.substring(0, slash), repository.substring(slash + 1), 1),
    RepositoryItemKind.PullRequest);
}

function pageOf(items: NotificationItem[], page: number, hasMore: boolean): Page<NotificationItem> {
  const req = new OffsetPageRequest(page, 20);
  return new Page<NotificationItem>(items, req, hasMore ? req.next() : undefined);
}

class FakeNotificationRepository implements NotificationRepository {
  pages: Map<string, Page<NotificationItem> | ApiError> = new Map();
  calls: string[] = [];
  marked: string[] = [];
  markErrors: Map<string, ApiError> = new Map();

  setPage(key: string, page: number, value: Page<NotificationItem> | ApiError): void {
    this.pages.set(key + '@' + page, value);
  }

  async notifications(owner: string, repo: string, request: PageRequest,
    unreadOnly: boolean, cancel?: CancellationSignal): Promise<Page<NotificationItem>> {
    const key = owner + '/' + repo;
    const pageNo = request instanceof OffsetPageRequest ? request.page : 1;
    this.calls.push(key + ':' + (unreadOnly ? 'unread' : 'all') + ':p' + pageNo);
    const result = this.pages.get(key + '@' + pageNo);
    if (result instanceof ApiError) {
      throw result;
    }
    if (result === undefined) {
      return Page.empty<NotificationItem>(request);
    }
    return result;
  }

  async markNotificationsRead(owner: string, repo: string, ids: string[]): Promise<void> {
    const key = owner + '/' + repo;
    const err = this.markErrors.get(key);
    if (err !== undefined) {
      throw err;
    }
    this.marked.push(key + ':' + ids.join(','));
  }
}

class AccountSwitchMarkRepo implements NotificationRepository {
  marked: string[] = [];
  cancelStates: boolean[] = [];
  readonly firstGate: Promise<void>;
  private releaseFirst: () => void = () => {};
  private calls: number = 0;

  constructor() {
    this.firstGate = new Promise<void>((resolve) => {
      this.releaseFirst = () => resolve();
    });
  }

  releaseFirstCall(): void {
    this.releaseFirst();
  }

  async notifications(owner: string, repo: string, request: PageRequest,
    unreadOnly: boolean, cancel?: CancellationSignal): Promise<Page<NotificationItem>> {
    const key = owner + '/' + repo;
    if (key === 'o/a') {
      return pageOf([item('a1', 'o/a', true, '2026-11-21T10:00:00Z')], 1, false);
    }
    if (key === 'o/b') {
      return pageOf([item('b1', 'o/b', true, '2026-11-20T10:00:00Z')], 1, false);
    }
    return Page.empty<NotificationItem>(request);
  }

  async markNotificationsRead(owner: string, repo: string, ids: string[],
    cancel?: CancellationSignal): Promise<void> {
    this.calls++;
    const myCall = this.calls;
    this.marked.push(owner + '/' + repo + ':' + ids.join(','));
    this.cancelStates.push(cancel !== undefined && cancel.isCanceled());
    if (myCall === 1) {
      await this.firstGate;
    }
    this.cancelStates.push(cancel !== undefined && cancel.isCanceled());
  }
}

class LiveUnreadRepo implements NotificationRepository {
  server: NotificationItem[] = [];
  lastRequestedPages: number[] = [];

  async notifications(owner: string, repo: string, request: PageRequest,
    unreadOnly: boolean, cancel?: CancellationSignal): Promise<Page<NotificationItem>> {
    const page = request instanceof OffsetPageRequest ? request.page : 1;
    const perPage = request instanceof OffsetPageRequest ? request.perPage : 20;
    this.lastRequestedPages.push(page);
    const filtered: NotificationItem[] = [];
    for (const it of this.server) {
      if (!unreadOnly || it.unread) {
        filtered.push(it);
      }
    }
    const start = (page - 1) * perPage;
    const slice = filtered.slice(start, start + perPage).slice();
    const req = new OffsetPageRequest(page, perPage);
    return new Page<NotificationItem>(slice, req, start + perPage < filtered.length ? req.next() : undefined);
  }

  async markNotificationsRead(owner: string, repo: string, ids: string[],
    cancel?: CancellationSignal): Promise<void> {
    this.server = this.server.filter((it: NotificationItem) => ids.indexOf(it.id) < 0);
  }
}

class RefreshRaceRepo implements NotificationRepository {
  blockB: boolean = false;
  private releaseB: () => void = () => {};
  private gateB: Promise<void>;

  constructor() {
    this.gateB = new Promise<void>((resolve) => {
      this.releaseB = () => resolve();
    });
  }

  releaseRepoB(): void {
    this.releaseB();
  }

  async notifications(owner: string, repo: string, request: PageRequest,
    unreadOnly: boolean, cancel?: CancellationSignal): Promise<Page<NotificationItem>> {
    if (owner + '/' + repo === 'o/b' && this.blockB) {
      await this.gateB;
    }
    if (owner + '/' + repo === 'o/a') {
      return pageOf([item('x1', 'o/a', true, '2026-11-21T10:00:00Z')], 1, false);
    }
    return Page.empty<NotificationItem>(request);
  }

  async markNotificationsRead(owner: string, repo: string, ids: string[],
    cancel?: CancellationSignal): Promise<void> {
  }
}

export default function notificationStoreTest() {
  describe('NotificationStore', () => {
    it('aggregates_sorted_items_across_repositories', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([item('n1', 'o/a', true, '2026-11-20T10:00:00Z')], 1, false));
      repo.setPage('o/b', 1, pageOf([item('n2', 'o/b', true, '2026-11-21T10:00:00Z')], 1, false));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a'), repoSummary('o', 'b')]);
      return store.load().then(() => {
        expect(store.totalCount()).assertEqual(2);
        expect(store.items[0].id).assertEqual('n2');
        expect(store.items[1].id).assertEqual('n1');
        expect(store.unreadCount()).assertEqual(2);
        expect(repo.calls.length).assertEqual(2);
        expect(repo.calls[0]).assertEqual('o/a:unread:p1');
        expect(store.ready).assertTrue();
        expect(store.loading).assertFalse();
        expect(store.hasMore).assertFalse();
      });
    });

    it('dedupes_repeated_items', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([
        item('n1', 'o/a', true, '2026-11-20T10:00:00Z'),
        item('n1', 'o/a', true, '2026-11-20T10:00:00Z')
      ], 1, false));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a')]);
      return store.load().then(() => {
        expect(store.totalCount()).assertEqual(1);
      });
    });

    it('switching_filter_reloads_with_all_flag', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([item('n1', 'o/a', true, '2026-11-20T10:00:00Z')], 1, false));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a')]);
      return store.load()
        .then(() => store.setFilter(NotificationFilter.All))
        .then(() => {
          expect(repo.calls.length).assertEqual(2);
          expect(repo.calls[1]).assertEqual('o/a:all:p1');
          expect(store.filter).assertEqual(NotificationFilter.All);
        });
    });

    it('load_more_consumes_per_repo_continuations_until_done', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([item('a1', 'o/a', true, '2026-11-20T10:00:00Z')], 1, true));
      repo.setPage('o/a', 2, pageOf([item('a2', 'o/a', true, '2026-11-19T10:00:00Z')], 2, false));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a')]);
      return store.load()
        .then(() => {
          expect(store.hasMore).assertTrue();
          expect(store.totalCount()).assertEqual(1);
          return store.loadMore();
        })
        .then(() => {
          expect(store.totalCount()).assertEqual(2);
          expect(store.hasMore).assertFalse();
          expect(store.loadingMore).assertFalse();
          expect(repo.calls[1]).assertEqual('o/a:unread:p2');
          return store.loadMore();
        })
        .then(() => {
          expect(repo.calls.length).assertEqual(2);
        });
    });

    it('load_more_keeps_failed_continuation_for_retry', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([item('a1', 'o/a', true, '2026-11-20T10:00:00Z')], 1, true));
      repo.setPage('o/a', 2,
        new ApiError(ApiErrorKind.ServerError, 500, 500, 'server error', 't', '/n'));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a')]);
      return store.load()
        .then(() => store.loadMore())
        .then(() => {
          expect(store.totalCount()).assertEqual(1);
          expect(store.hasMore).assertTrue();
          expect(store.hasPartialFailure()).assertTrue();
          expect(store.loadingMore).assertFalse();
          repo.setPage('o/a', 2, pageOf([item('a2', 'o/a', true, '2026-11-19T10:00:00Z')], 2, false));
          return store.loadMore();
        })
        .then(() => {
          expect(repo.calls[2]).assertEqual('o/a:unread:p2');
          expect(store.totalCount()).assertEqual(2);
          expect(store.hasMore).assertFalse();
          expect(store.failedRepoCount).assertEqual(0);
        });
    });

    it('all_repos_failed_sets_error_message_and_partial_flag', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, new ApiError(ApiErrorKind.Unauthorized, 401, 401, 'denied', '', '/n'));
      repo.setPage('o/b', 1, new ApiError(ApiErrorKind.Network, 0, 0, 'offline', '', '/n'));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a'), repoSummary('o', 'b')]);
      return store.load().then(() => {
        expect(store.failedRepoCount).assertEqual(2);
        expect(store.hasPartialFailure()).assertTrue();
        expect(store.errorMessage.length > 0).assertTrue();
        expect(store.totalCount()).assertEqual(0);
        expect(store.loading).assertFalse();
      });
    });

    it('mixed_failure_and_empty_success_still_flags_failure', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, new ApiError(ApiErrorKind.ServerError, 500, 500, 'err', '', '/n'));
      repo.setPage('o/b', 1, Page.empty<NotificationItem>(new OffsetPageRequest()));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a'), repoSummary('o', 'b')]);
      return store.load().then(() => {
        expect(store.totalCount()).assertEqual(0);
        expect(store.hasPartialFailure()).assertTrue();
        expect(store.failedRepoCount).assertEqual(1);
      });
    });

    it('mark_read_removes_item_from_unread_view', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([item('n1', 'o/a', true, '2026-11-20T10:00:00Z')], 1, false));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a')]);
      return store.load()
        .then(() => store.markRead(store.items[0]))
        .then((ok: boolean) => {
          expect(ok).assertTrue();
          expect(repo.marked.length).assertEqual(1);
          expect(repo.marked[0]).assertEqual('o/a:n1');
          expect(store.unreadCount()).assertEqual(0);
          expect(store.visibleItems().length).assertEqual(0);
        });
    });

    it('mark_read_failure_keeps_item_and_reports_error', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([item('n1', 'o/a', true, '2026-11-20T10:00:00Z')], 1, false));
      repo.markErrors.set('o/a', new ApiError(ApiErrorKind.Unauthorized, 401, 401, 'unauthorized', 't1', '/n'));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a')]);
      return store.load()
        .then(() => store.markRead(store.items[0]))
        .then((ok: boolean) => {
          expect(ok).assertFalse();
          expect(store.visibleItems().length).assertEqual(1);
          expect(store.unreadCount()).assertEqual(1);
          expect(store.errorMessage.length > 0).assertTrue();
        });
    });

    it('mark_all_read_groups_ids_per_repository', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([
        item('a1', 'o/a', true, '2026-11-20T10:00:00Z'),
        item('a2', 'o/a', true, '2026-11-19T10:00:00Z')
      ], 1, false));
      repo.setPage('o/b', 1, pageOf([item('b1', 'o/b', true, '2026-11-21T10:00:00Z')], 1, false));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a'), repoSummary('o', 'b')]);
      return store.load()
        .then(() => store.markAllRead())
        .then((marked: number) => {
          expect(marked).assertEqual(3);
          expect(repo.marked.length).assertEqual(2);
          const containsA = repo.marked.some((entry: string) => entry === 'o/a:a1,a2'
            || entry === 'o/a:a2,a1');
          expect(containsA).assertTrue();
          expect(repo.marked.indexOf('o/b:b1') >= 0).assertTrue();
          expect(store.unreadCount()).assertEqual(0);
        });
    });

    it('mark_all_read_partial_failure_keeps_failed_items_unread', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([item('a1', 'o/a', true, '2026-11-20T10:00:00Z')], 1, false));
      repo.setPage('o/b', 1, pageOf([item('b1', 'o/b', true, '2026-11-21T10:00:00Z')], 1, false));
      repo.markErrors.set('o/b', new ApiError(ApiErrorKind.ServerError, 500, 500, 'err', '', '/n'));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a'), repoSummary('o', 'b')]);
      return store.load()
        .then(() => store.markAllRead())
        .then((marked: number) => {
          expect(marked).assertEqual(1);
          expect(store.unreadCount()).assertEqual(1);
          expect(store.visibleItems().length).assertEqual(1);
          expect(store.visibleItems()[0].id).assertEqual('b1');
          expect(store.errorMessage.length > 0).assertTrue();
          expect(store.markingRead).assertFalse();
        });
    });

    it('mark_all_read_respects_repository_filter', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([item('a1', 'o/a', true, '2026-11-20T10:00:00Z')], 1, false));
      repo.setPage('o/b', 1, pageOf([item('b1', 'o/b', true, '2026-11-21T10:00:00Z')], 1, false));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a'), repoSummary('o', 'b')]);
      return store.load().then(() => {
        store.setRepoFilter('o/b');
        return store.markAllRead();
      }).then((marked: number) => {
        expect(marked).assertEqual(1);
        expect(repo.marked.length).assertEqual(1);
        expect(repo.marked[0]).assertEqual('o/b:b1');
        expect(store.unreadCount()).assertEqual(1);
      });
    });

    it('counts_partial_repository_failures', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([item('n1', 'o/a', true, '2026-11-20T10:00:00Z')], 1, false));
      repo.setPage('o/b', 1,
        new ApiError(ApiErrorKind.ServerError, 500, 500, 'server error', 't2', '/n'));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a'), repoSummary('o', 'b')]);
      return store.load().then(() => {
        expect(store.failedRepoCount).assertEqual(1);
        expect(store.hasPartialFailure()).assertTrue();
        expect(store.totalCount()).assertEqual(1);
      });
    });

    it('repo_filter_limits_visible_items', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([item('n1', 'o/a', true, '2026-11-20T10:00:00Z')], 1, false));
      repo.setPage('o/b', 1, pageOf([item('n2', 'o/b', true, '2026-11-21T10:00:00Z')], 1, false));
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a'), repoSummary('o', 'b')]);
      return store.load().then(() => {
        store.setRepoFilter('o/b');
        expect(store.visibleItems().length).assertEqual(1);
        expect(store.visibleItems()[0].id).assertEqual('n2');
        expect(store.unreadCountFor('o/a')).assertEqual(1);
      });
    });

    it('changing_account_resets_loaded_state', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.setPage('o/a', 1, pageOf([item('n1', 'o/a', true, '2026-11-20T10:00:00Z')], 1, false));
      const store = new NotificationStore(repo);
      const repos = [repoSummary('o', 'a')];
      store.initialize('acc', repos);
      return store.load().then(() => {
        store.initialize('other', repos);
        expect(store.totalCount()).assertEqual(0);
        expect(store.ready).assertFalse();
        expect(store.hasMore).assertFalse();
      });
    });

    it('mark_all_read_stops_after_account_change_and_resets_flags', 0, () => {
      const repo = new AccountSwitchMarkRepo();
      const store = new NotificationStore(repo);
      store.initialize('acc-1', [repoSummary('o', 'a'), repoSummary('o', 'b')]);
      return store.load().then(() => {
        expect(store.totalCount()).assertEqual(2);
        const task = store.markAllRead();
        store.initialize('acc-2', [repoSummary('o', 'c')]);
        expect(store.markingRead).assertFalse();
        repo.releaseFirstCall();
        return task;
      }).then((marked: number) => {
        expect(marked).assertEqual(0);
        expect(repo.marked.length).assertEqual(1);
        expect(repo.marked[0].indexOf('o/a:') === 0).assertTrue();
        expect(repo.cancelStates[1]).assertTrue();
        expect(store.totalCount()).assertEqual(0);
        expect(store.markingRead).assertFalse();
        expect(store.errorMessage).assertEqual('');
      });
    });

    it('unread_pagination_rebases_to_page_one_after_marking_read', 0, () => {
      const repo = new LiveUnreadRepo();
      for (let i = 0; i < 21; i++) {
        repo.server.push(item('u' + ('0' + i.toString()).slice(-2), 'o/a', true,
          '2026-11-20T10:00:' + ('0' + i.toString()).slice(-2) + 'Z'));
      }
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a')]);
      return store.load().then(() => {
        expect(store.totalCount()).assertEqual(20);
        expect(store.hasMore).assertTrue();
        return store.markAllRead();
      }).then((marked: number) => {
        expect(marked).assertEqual(20);
        expect(store.totalCount()).assertEqual(0);
        expect(store.hasMore).assertTrue();
        return store.loadMore();
      }).then(() => {
        expect(repo.lastRequestedPages[repo.lastRequestedPages.length - 1]).assertEqual(1);
        expect(store.totalCount()).assertEqual(1);
        expect(store.hasMore).assertFalse();
        expect(store.items[0].id).assertEqual('u20');
      });
    });

    it('inflight_refresh_does_not_resurrect_confirmed_read_items', 0, () => {
      const repo = new RefreshRaceRepo();
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a'), repoSummary('o', 'b')]);
      return store.load().then(() => {
        expect(store.totalCount()).assertEqual(1);
        repo.blockB = true;
        const refreshTask = store.refresh();
        return store.markRead(store.items[0]).then((ok: boolean) => {
          expect(ok).assertTrue();
          expect(store.totalCount()).assertEqual(0);
          repo.releaseRepoB();
          return refreshTask;
        });
      }).then(() => {
        expect(store.totalCount()).assertEqual(0);
        expect(store.unreadCount()).assertEqual(0);
      });
    });
  });
}
