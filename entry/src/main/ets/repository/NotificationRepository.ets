import { JSON as ArkJSON } from '@kit.ArkTS';

import { ApiError, ApiErrorKind } from '../common/ApiError';
import { CancellationSignal } from '../common/Cancellation';
import { DEFAULT_PER_PAGE, OffsetPageRequest, Page, PageRequest } from '../common/Pager';
import { HttpResult } from '../network/HttpClient';
import { HttpPort } from '../network/HttpPort';
import { HttpMethod } from '../network/NetworkPolicy';
import { RequestSpec, kv } from '../network/RequestSpec';
import { NotificationDto } from '../model/CollaborationDtos';
import { NotificationItem, RepositoryItemKind, RepositoryItemRef } from '../model/CollaborationEntities';
import { NotificationRepository } from './Ports';

const FORM_CONTENT_TYPE: string = 'application/x-www-form-urlencoded';

function segment(value: string): string {
  return encodeURIComponent(value);
}

function text(value: string | undefined): string {
  return value === undefined ? '' : value.trim();
}

function positiveInteger(value: string | number | undefined): number {
  if (value === undefined) {
    return 0;
  }
  const parsed = typeof value === 'number' ? value : Number(value);
  return Number.isFinite(parsed) && parsed > 0 ? Math.floor(parsed) : 0;
}

function canonicalRepoName(value: string): boolean {
  const slash = value.indexOf('/');
  return slash > 0 && slash < value.length - 1;
}

class NotificationTarget {
  readonly owner: string;
  readonly repo: string;
  readonly number: number;
  readonly kind: RepositoryItemKind;

  constructor(owner: string, repo: string, number: number, kind: RepositoryItemKind) {
    this.owner = owner;
    this.repo = repo;
    this.number = number;
    this.kind = kind;
  }
}

function targetFromHtmlUrl(value: string | undefined): NotificationTarget | undefined {
  const raw = text(value).split('?')[0].split('#')[0];
  if (raw.length === 0) {
    return undefined;
  }
  const parts: string[] = [];
  for (const part of raw.split('/')) {
    if (part.length > 0) {
      parts.push(part);
    }
  }
  const markers: string[] = ['issues', 'issue', 'pulls', 'pull', 'merge_requests'];
  for (let index = 0; index < parts.length; index++) {
    const marker = parts[index];
    if (markers.indexOf(marker) < 0 || index < 2 || index + 1 >= parts.length) {
      continue;
    }
    const owner = parts[index - 2];
    const repo = parts[index - 1];
    const number = positiveInteger(parts[index + 1]);
    if (owner.length === 0 || repo.length === 0 || number <= 0) {
      continue;
    }
    const kind = marker.indexOf('issue') >= 0 ? RepositoryItemKind.Issue : RepositoryItemKind.PullRequest;
    return new NotificationTarget(owner, repo, number, kind);
  }
  return undefined;
}

// repository 字段既用于展示也用于已读回执的 API scope，只放规范 owner/repo，不放带空格的 human_name
function repositoryScope(dto: NotificationDto, fallback: string): string {
  const fullName = dto.repository === undefined ? '' : text(dto.repository.full_name);
  if (canonicalRepoName(fullName)) {
    return fullName;
  }
  return fallback;
}

export function mapNotification(dto: NotificationDto, fallbackRepository: string): NotificationItem {
  const target = targetFromHtmlUrl(dto.html_url);
  return new NotificationItem(
    dto.id === undefined ? '' : String(dto.id),
    repositoryScope(dto, fallbackRepository),
    dto.type === undefined ? '' : dto.type,
    dto.content === undefined ? '' : dto.content,
    dto.unread === true,
    dto.update_at === undefined ? '' : dto.update_at,
    target === undefined ? undefined
      : new RepositoryItemRef(target.owner, target.repo, target.number),
    target === undefined ? undefined : target.kind
  );
}

function parseObject(res: HttpResult, endpoint: string): Object | Object[] {
  let parsed: Object | Object[] | undefined = undefined;
  try {
    parsed = ArkJSON.parse(res.body) as Object | Object[];
  } catch {
    parsed = undefined;
  }
  if (parsed === undefined || parsed === null) {
    throw new ApiError(ApiErrorKind.Parse, res.status, 0, 'malformed notification payload', '', endpoint);
  }
  return parsed;
}

function listFrom(parsed: Object | Object[]): NotificationDto[] {
  if (Array.isArray(parsed)) {
    return parsed as NotificationDto[];
  }
  const list = (parsed as Record<string, Object>)['list'];
  if (list === undefined || list === null || !Array.isArray(list)) {
    return [];
  }
  return list as NotificationDto[];
}

function totalFrom(parsed: Object | Object[]): number | undefined {
  if (Array.isArray(parsed)) {
    return undefined;
  }
  const raw = (parsed as Record<string, Object>)['total'];
  if (typeof raw === 'number') {
    return Number.isFinite(raw) && raw >= 0 ? Math.floor(raw) : undefined;
  }
  if (typeof raw === 'string' && raw.trim().length > 0) {
    const n = Number(raw);
    return Number.isFinite(n) && n >= 0 ? Math.floor(n) : undefined;
  }
  return undefined;
}

export class NotificationApiRepository implements NotificationRepository {
  private readonly http: HttpPort;

  constructor(http: HttpPort) {
    this.http = http;
  }

  async notifications(owner: string, repo: string, request: PageRequest, unreadOnly: boolean,
    cancel?: CancellationSignal): Promise<Page<NotificationItem>> {
    const endpoint = '/repos/' + segment(owner) + '/' + segment(repo) + '/notifications';
    const pageNo = request instanceof OffsetPageRequest ? request.page : 1;
    const perPage = request instanceof OffsetPageRequest ? request.perPage : DEFAULT_PER_PAGE;
    // 不传 type 参数：服务端不接受 type=all，类型标签在客户端按返回 type 展示即可
    const query: string[] = [
      kv('page', pageNo),
      kv('per_page', perPage),
      kv('unread', unreadOnly)
    ];
    const spec = new RequestSpec(HttpMethod.GET, endpoint, query, false, true);
    const res = await this.http.request(spec, cancel);
    const parsed = parseObject(res, endpoint);
    const list = listFrom(parsed);
    const total = totalFrom(parsed);
    const items: NotificationItem[] = [];
    for (const dto of list) {
      items.push(mapNotification(dto, owner + '/' + repo));
    }
    const hasMore = items.length === 0 ? false
      : total !== undefined ? pageNo * perPage < total : items.length >= perPage;
    const next = hasMore ? new OffsetPageRequest(pageNo + 1, perPage) : undefined;
    return new Page<NotificationItem>(items, request, next);
  }

  async markNotificationsRead(owner: string, repo: string, ids: string[],
    cancel?: CancellationSignal): Promise<void> {
    if (ids.length === 0) {
      return;
    }
    const endpoint = '/repos/' + segment(owner) + '/' + segment(repo) + '/notifications';
    // 服务端要求 x-www-form-urlencoded 表单中重复 ids 字段
    const form: string[] = [];
    for (const id of ids) {
      if (id.trim().length > 0) {
        form.push(kv('ids', id));
      }
    }
    if (form.length === 0) {
      return;
    }
    const spec = new RequestSpec(HttpMethod.PUT, endpoint, [], false, true,
      form.join('&'), false, FORM_CONTENT_TYPE);
    await this.http.request(spec, cancel);
  }
}
