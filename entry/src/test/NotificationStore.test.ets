import { describe, it, expect } from '@ohos/hypium';

import { ApiError, ApiErrorKind } from '../main/ets/common/ApiError';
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

class FakeNotificationRepository implements NotificationRepository {
  responses: Map<string, NotificationItem[] | ApiError> = new Map();
  calls: string[] = [];
  marked: string[] = [];
  markError: ApiError | undefined = undefined;

  async notifications(owner: string, repo: string, request: PageRequest,
    unreadOnly: boolean): Promise<Page<NotificationItem>> {
    const key = owner + '/' + repo;
    this.calls.push(key + ':' + (unreadOnly ? 'unread' : 'all'));
    const result = this.responses.get(key);
    if (result instanceof ApiError) {
      throw result;
    }
    if (result === undefined) {
      return Page.empty<NotificationItem>(request);
    }
    return new Page<NotificationItem>(result, request, undefined);
  }

  async markNotificationsRead(owner: string, repo: string, ids: string[]): Promise<void> {
    if (this.markError !== undefined) {
      throw this.markError;
    }
    this.marked.push(owner + '/' + repo + ':' + ids.join(','));
  }
}

export default function notificationStoreTest() {
  describe('NotificationStore', () => {
    it('aggregates_sorted_items_across_repositories', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.responses.set('o/a', [item('n1', 'o/a', true, '2026-11-20T10:00:00Z')]);
      repo.responses.set('o/b', [item('n2', 'o/b', true, '2026-11-21T10:00:00Z')]);
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a'), repoSummary('o', 'b')]);
      return store.load().then(() => {
        expect(store.totalCount()).assertEqual(2);
        expect(store.items[0].id).assertEqual('n2');
        expect(store.items[1].id).assertEqual('n1');
        expect(store.unreadCount()).assertEqual(2);
        expect(repo.calls.length).assertEqual(2);
        expect(repo.calls[0].endsWith(':unread')).assertTrue();
        expect(store.ready).assertTrue();
        expect(store.loading).assertFalse();
      });
    });

    it('dedupes_repeated_items', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.responses.set('o/a', [
        item('n1', 'o/a', true, '2026-11-20T10:00:00Z'),
        item('n1', 'o/a', true, '2026-11-20T10:00:00Z')
      ]);
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a')]);
      return store.load().then(() => {
        expect(store.totalCount()).assertEqual(1);
      });
    });

    it('switching_filter_reloads_with_all_flag', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.responses.set('o/a', [item('n1', 'o/a', true, '2026-11-20T10:00:00Z')]);
      const store = new NotificationStore(repo);
      store.initialize('acc', [repoSummary('o', 'a')]);
      return store.load()
        .then(() => store.setFilter(NotificationFilter.All))
        .then(() => {
          expect(repo.calls.length).assertEqual(2);
          expect(repo.calls[1].endsWith(':all')).assertTrue();
          expect(store.filter).assertEqual(NotificationFilter.All);
        });
    });

    it('mark_read_removes_item_from_unread_view', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.responses.set('o/a', [item('n1', 'o/a', true, '2026-11-20T10:00:00Z')]);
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
      repo.responses.set('o/a', [item('n1', 'o/a', true, '2026-11-20T10:00:00Z')]);
      repo.markError = new ApiError(ApiErrorKind.Unauthorized, 401, 401, 'unauthorized', 't1', '/n');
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
      repo.responses.set('o/a', [
        item('a1', 'o/a', true, '2026-11-20T10:00:00Z'),
        item('a2', 'o/a', true, '2026-11-19T10:00:00Z')
      ]);
      repo.responses.set('o/b', [item('b1', 'o/b', true, '2026-11-21T10:00:00Z')]);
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

    it('mark_all_read_respects_repository_filter', 0, () => {
      const repo = new FakeNotificationRepository();
      repo.responses.set('o/a', [item('a1', 'o/a', true, '2026-11-20T10:00:00Z')]);
      repo.responses.set('o/b', [item('b1', 'o/b', true, '2026-11-21T10:00:00Z')]);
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
      repo.responses.set('o/a', [item('n1', 'o/a', true, '2026-11-20T10:00:00Z')]);
      repo.responses.set('o/b',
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
      repo.responses.set('o/a', [item('n1', 'o/a', true, '2026-11-20T10:00:00Z')]);
      repo.responses.set('o/b', [item('n2', 'o/b', true, '2026-11-21T10:00:00Z')]);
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
      repo.responses.set('o/a', [item('n1', 'o/a', true, '2026-11-20T10:00:00Z')]);
      const store = new NotificationStore(repo);
      const repos = [repoSummary('o', 'a')];
      store.initialize('acc', repos);
      return store.load().then(() => {
        store.initialize('other', repos);
        expect(store.totalCount()).assertEqual(0);
        expect(store.ready).assertFalse();
      });
    });
  });
}
