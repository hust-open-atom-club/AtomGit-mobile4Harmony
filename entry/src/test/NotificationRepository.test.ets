import { describe, it, expect } from '@ohos/hypium';

import { ApiError, ApiErrorKind } from '../main/ets/common/ApiError';
import { OffsetPageRequest, Page } from '../main/ets/common/Pager';
import { NotificationItem, RepositoryItemKind } from '../main/ets/model/CollaborationEntities';
import { NotificationApiRepository } from '../main/ets/repository/NotificationRepository';
import { FakeHttp } from './fakes/FakeHttp';

function wrapperBody(): string {
  return '{"total":2,"list":['
    + '{"id":"n1","content":"fix: normalize errors","type":"merge_requests_open","unread":true,'
    + '"update_at":"2026-11-20T10:00:00+08:00",'
    + '"html_url":"https://gitcode.com/owner/repo/merge_requests/78",'
    + '"actor":{"id":1,"login":"mudongliang","name":"mudongliang"},'
    + '"repository":{"id":1,"full_name":"owner/repo","human_name":"OWNER / repo"}},'
    + '{"id":2,"content":"issue note","type":"issue_open","unread":false,'
    + '"update_at":"2026-11-19T10:00:00+08:00",'
    + '"html_url":"https://atomgit.com/owner/repo/issues/12",'
    + '"repository":{"full_name":"owner/repo"}}'
    + ']}';
}

export default function notificationRepositoryTest() {
  describe('NotificationRepository', () => {
    it('maps_wrapper_payload_and_resolves_targets', 0, () => {
      const http = new FakeHttp();
      http.onJson('/api/v5/repos/owner/repo/notifications', wrapperBody());
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(), true)
        .then((page: Page<NotificationItem>) => {
          expect(page.items.length).assertEqual(2);
          expect(page.items[0].id).assertEqual('n1');
          expect(page.items[0].unread).assertTrue();
          expect(page.items[0].repository).assertEqual('owner/repo');
          expect(page.items[0].subjectType).assertEqual('merge_requests_open');
          expect(page.items[0].targetKind).assertEqual(RepositoryItemKind.PullRequest);
          expect(page.items[0].target?.key()).assertEqual('owner/repo#78');
          expect(page.items[1].id).assertEqual('2');
          expect(page.items[1].unread).assertFalse();
          expect(page.items[1].targetKind).assertEqual(RepositoryItemKind.Issue);
          expect(page.items[1].target?.key()).assertEqual('owner/repo#12');
          expect(page.hasMore).assertFalse();
        });
    });

    it('sends_type_and_unread_filters', 0, () => {
      const http = new FakeHttp();
      http.onJson('/api/v5/repos/owner/repo/notifications', '{"total":0,"list":[]}');
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(), true)
        .then(() => {
          expect(http.requestedUrls[0].indexOf('type=all') >= 0).assertTrue();
          expect(http.requestedUrls[0].indexOf('unread=true') >= 0).assertTrue();
          return repo.notifications('owner', 'repo', new OffsetPageRequest(), false);
        })
        .then(() => {
          expect(http.requestedUrls[1].indexOf('unread=false') >= 0).assertTrue();
        });
    });

    it('marks_notifications_read_with_put_and_ids', 0, () => {
      const http = new FakeHttp();
      http.onJson('/api/v5/repos/owner/repo/notifications', '');
      const repo = new NotificationApiRepository(http);
      return repo.markNotificationsRead('owner', 'repo', ['n1', 'n2']).then(() => {
        expect(http.lastMethod).assertEqual('PUT');
        expect(http.requestedUrls[0].indexOf('/api/v5/repos/owner/repo/notifications?') >= 0).assertTrue();
        expect(http.requestedUrls[0].indexOf('ids=n1%2Cn2') >= 0).assertTrue();
      });
    });

    it('skips_mark_when_ids_are_empty', 0, () => {
      const http = new FakeHttp();
      const repo = new NotificationApiRepository(http);
      return repo.markNotificationsRead('owner', 'repo', []).then(() => {
        expect(http.requestedUrls.length).assertEqual(0);
      });
    });

    it('treats_missing_list_as_empty', 0, () => {
      const http = new FakeHttp();
      http.onJson('/api/v5/repos/owner/repo/notifications', '{"total":0}');
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(), true)
        .then((page: Page<NotificationItem>) => {
          expect(page.items.length).assertEqual(0);
        });
    });

    it('rejects_malformed_payload', 0, () => {
      const http = new FakeHttp();
      http.onJson('/api/v5/repos/owner/repo/notifications', 'not-json');
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(), true)
        .then(() => {
          expect(true).assertFalse();
        })
        .catch((err: ApiError) => {
          expect(err instanceof ApiError).assertTrue();
          expect(err.kind).assertEqual(ApiErrorKind.Parse);
        });
    });

    it('propagates_unauthorized_unchanged', 0, () => {
      const http = new FakeHttp();
      const denied = new ApiError(ApiErrorKind.Unauthorized, 401, 401, 'unauthorized', 't1',
        '/repos/owner/repo/notifications');
      http.onError('/api/v5/repos/owner/repo/notifications', denied);
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(), true)
        .then(() => {
          expect(true).assertFalse();
        })
        .catch((err: ApiError) => {
          expect(err).assertEqual(denied);
          expect(err.requiresReLogin()).assertTrue();
        });
    });
  });
}
