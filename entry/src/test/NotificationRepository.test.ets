import { describe, it, expect } from '@ohos/hypium';

import { ApiError, ApiErrorKind } from '../main/ets/common/ApiError';
import { CancellationSignal } from '../main/ets/common/Cancellation';
import { OffsetPageRequest, Page } from '../main/ets/common/Pager';
import { HttpResult } from '../main/ets/network/HttpClient';
import { HttpPort } from '../main/ets/network/HttpPort';
import { HttpMethod } from '../main/ets/network/NetworkPolicy';
import { RequestSpec, buildHeaders } from '../main/ets/network/RequestSpec';
import { NotificationItem, RepositoryItemKind } from '../main/ets/model/CollaborationEntities';
import { NotificationApiRepository } from '../main/ets/repository/NotificationRepository';

class RecordingHttp implements HttpPort {
  requests: RequestSpec[] = [];
  results: Array<HttpResult | ApiError> = [];

  async request(spec: RequestSpec, cancel?: CancellationSignal): Promise<HttpResult> {
    this.requests.push(spec);
    if (this.results.length === 0) {
      return new HttpResult('{"total":0,"list":[]}', 200, undefined, false);
    }
    const next = this.results.shift();
    if (next instanceof ApiError) {
      throw next;
    }
    return next as HttpResult;
  }
}

function okJson(body: string): HttpResult {
  return new HttpResult(body, 200, undefined, false);
}

function wrapperBody(count: number, total: number): string {
  const items: string[] = [];
  for (let i = 0; i < count; i++) {
    items.push('{"id":"n' + i + '","content":"item ' + i + '","type":"issue_open","unread":true,'
      + '"update_at":"2026-12-20T10:00:00+08:00","html_url":"https://atomgit.com/owner/repo/issues/1","repository":{"full_name":"owner/repo"}}');
  }
  return '{"total":' + total + ',"list":[' + items.join(',') + ']}';
}

export default function notificationRepositoryTest() {
  describe('NotificationRepository', () => {
    it('maps_wrapper_payload_and_resolves_targets', 0, () => {
      const http = new RecordingHttp();
      http.results.push(okJson('{"total":2,"list":['
        + '{"id":"bb7b5935fcd141ada9e53416a8522c41","content":"fix: normalize errors","type":"merge_requests_open","unread":true,'
        + '"update_at":"2026-11-20T10:00:00+08:00","html_url":"https://atomgit.com/owner/repo/pull/78",'
        + '"repository":{"id":1,"full_name":"owner/repo","human_name":"OWNER / repo"}},'
        + '{"id":2,"content":"issue note","type":"issue_open","unread":false,'
        + '"update_at":"2026-11-19T10:00:00+08:00","html_url":"https://atomgit.com/owner/repo/issues/12",'
        + '"repository":{"full_name":"owner/repo"}}'
        + ']}'));
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(), true)
        .then((page: Page<NotificationItem>) => {
          expect(page.items.length).assertEqual(2);
          expect(page.items[0].id).assertEqual('bb7b5935fcd141ada9e53416a8522c41');
          expect(page.items[0].unread).assertTrue();
          expect(page.items[0].repository).assertEqual('owner/repo');
          expect(page.items[0].subjectType).assertEqual('merge_requests_open');
          expect(page.items[0].updatedAt).assertEqual('2026-11-20T10:00:00+08:00');
          expect(page.items[0].targetKind).assertEqual(RepositoryItemKind.PullRequest);
          expect(page.items[0].target?.key() ?? '').assertEqual('owner/repo#78');
          expect(page.items[1].id).assertEqual('2');
          expect(page.items[1].unread).assertFalse();
          expect(page.items[1].targetKind).assertEqual(RepositoryItemKind.Issue);
          expect(page.items[1].target?.key() ?? '').assertEqual('owner/repo#12');
          expect(page.hasMore).assertFalse();
        });
    });

    it('keeps_non_item_html_urls_without_target', 0, () => {
      const http = new RecordingHttp();
      http.results.push(okJson('{"total":1,"list":[{"id":"c1","content":"commit pushed",'
        + '"type":"commit","unread":true,"update_at":"2026-11-20T10:00:00+08:00",'
        + '"html_url":"https://atomgit.com/owner/repo/commit/abc","repository":{"full_name":"owner/repo"}}]}'));
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(), true)
        .then((page: Page<NotificationItem>) => {
          expect(page.items[0].target).assertUndefined();
          expect(page.items[0].targetKind).assertUndefined();
        });
    });

    it('repository_scope_uses_full_name_or_fetch_scope_not_human_name', 0, () => {
      const http = new RecordingHttp();
      http.results.push(okJson('{"total":2,"list":['
        + '{"id":"n1","content":"a","type":"issue_open","unread":true,"repository":{"human_name":"OWNER / repo"}},'
        + '{"id":"n2","content":"b","type":"issue_open","unread":true,"repository":{"full_name":"full/name"}}'
        + ']}'));
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(), true)
        .then((page: Page<NotificationItem>) => {
          expect(page.items[0].repository).assertEqual('owner/repo');
          expect(page.items[1].repository).assertEqual('full/name');
        });
    });

    it('omits_type_param_and_forwards_page_per_page_and_unread', 0, () => {
      const http = new RecordingHttp();
      http.results.push(okJson(wrapperBody(20, 45)));
      http.results.push(okJson(wrapperBody(20, 45)));
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(2, 20), true)
        .then((page: Page<NotificationItem>) => {
          const q = http.requests[0].query.join('&');
          expect(q.indexOf('page=2') >= 0).assertTrue();
          expect(q.indexOf('per_page=20') >= 0).assertTrue();
          expect(q.indexOf('unread=true') >= 0).assertTrue();
          expect(q.indexOf('type=')).assertEqual(-1);
          expect(page.hasMore).assertTrue();
          expect(page.nextRequest instanceof OffsetPageRequest).assertTrue();
          expect((page.nextRequest as OffsetPageRequest).page).assertEqual(3);
          return repo.notifications('owner', 'repo', new OffsetPageRequest(1, 20), false);
        })
        .then(() => {
          expect(http.requests[1].query.join('&').indexOf('unread=false') >= 0).assertTrue();
        });
    });

    it('pagination_stops_when_total_reached_or_page_short', 0, () => {
      const http = new RecordingHttp();
      http.results.push(okJson(wrapperBody(5, 25)));
      http.results.push(okJson('{"list":['
        + '{"id":"a","content":"a","type":"issue_open","unread":true},{"id":"b","content":"b","type":"issue_open","unread":true}'
        + ']}'));
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(2, 20), true)
        .then((page: Page<NotificationItem>) => {
          expect(page.hasMore).assertFalse();
          return repo.notifications('owner', 'repo', new OffsetPageRequest(1, 2), true);
        })
        .then((page: Page<NotificationItem>) => {
          expect(page.hasMore).assertTrue();
        });
    });

    it('marks_notifications_read_with_put_form_body', 0, () => {
      const http = new RecordingHttp();
      http.results.push(okJson(''));
      const repo = new NotificationApiRepository(http);
      return repo.markNotificationsRead('owner', 'repo', ['id-a', 'id,2']).then(() => {
        expect(http.requests.length).assertEqual(1);
        const spec = http.requests[0];
        expect(spec.method).assertEqual(HttpMethod.PUT);
        expect(spec.path).assertEqual('/repos/owner/repo/notifications');
        expect(spec.query.length).assertEqual(0);
        expect(spec.body).assertEqual('ids=id-a&ids=id%2C2');
        expect(spec.retryable).assertFalse();
        expect(buildHeaders(spec, 'TOK')['Content-Type']).assertEqual('application/x-www-form-urlencoded');
      });
    });

    it('skips_mark_when_ids_are_empty', 0, () => {
      const http = new RecordingHttp();
      const repo = new NotificationApiRepository(http);
      return repo.markNotificationsRead('owner', 'repo', []).then(() => {
        expect(http.requests.length).assertEqual(0);
      });
    });

    it('treats_missing_list_as_empty', 0, () => {
      const http = new RecordingHttp();
      http.results.push(okJson('{"total":0}'));
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(), true)
        .then((page: Page<NotificationItem>) => {
          expect(page.items.length).assertEqual(0);
          expect(page.hasMore).assertFalse();
        });
    });

    it('rejects_malformed_payload', 0, () => {
      const http = new RecordingHttp();
      http.results.push(okJson('not-json'));
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(), true)
        .then(() => {
          throw new Error('expected parse error');
        }, (err: Object) => {
          expect(err instanceof ApiError).assertTrue();
          expect((err as ApiError).kind).assertEqual(ApiErrorKind.Parse);
        });
    });

    it('propagates_unauthorized_unchanged', 0, () => {
      const http = new RecordingHttp();
      const denied = new ApiError(ApiErrorKind.Unauthorized, 401, 401, 'unauthorized', 't1',
        '/repos/owner/repo/notifications');
      http.results.push(denied);
      const repo = new NotificationApiRepository(http);
      return repo.notifications('owner', 'repo', new OffsetPageRequest(), true)
        .then(() => {
          throw new Error('expected unauthorized');
        }, (err: Object) => {
          expect(err).assertEqual(denied);
          expect((err as ApiError).requiresReLogin()).assertTrue();
        });
    });
  });
}
