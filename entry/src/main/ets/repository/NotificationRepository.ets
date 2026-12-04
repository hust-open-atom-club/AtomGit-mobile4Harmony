import { JSON as ArkJSON } from '@kit.ArkTS';

import { ApiError, ApiErrorKind } from '../common/ApiError';
import { CancellationSignal } from '../common/Cancellation';
import { Page, PageRequest } from '../common/Pager';
import { HttpResult } from '../network/HttpClient';
import { HttpPort } from '../network/HttpPort';
import { HttpMethod } from '../network/NetworkPolicy';
import { RequestSpec, kv } from '../network/RequestSpec';
import { NotificationDto } from '../model/CollaborationDtos';
import { NotificationItem, RepositoryItemKind, RepositoryItemRef } from '../model/CollaborationEntities';
import { NotificationRepository } from './Ports';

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

function repositoryName(dto: NotificationDto, fallback: string): string {
  const repository = dto.repository;
  if (repository === undefined) {
    return fallback;
  }
  const fullName = text(repository.full_name);
  if (fullName.length > 0) {
    return fullName;
  }
  const humanName = text(repository.human_name);
  return humanName.length > 0 ? humanName : fallback;
}

export function mapNotification(dto: NotificationDto, fallbackRepository: string): NotificationItem {
  const target = targetFromHtmlUrl(dto.html_url);
  return new NotificationItem(
    dto.id === undefined ? '' : String(dto.id),
    repositoryName(dto, fallbackRepository),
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
  const wrapper = parsed as Record<string, Object>;
  const list = wrapper['list'];
  if (list === undefined || list === null) {
    return [];
  }
  if (!Array.isArray(list)) {
    return [];
  }
  return list as NotificationDto[];
}

export class NotificationApiRepository implements NotificationRepository {
  private readonly http: HttpPort;

  constructor(http: HttpPort) {
    this.http = http;
  }

  async notifications(owner: string, repo: string, request: PageRequest, unreadOnly: boolean,
    cancel?: CancellationSignal): Promise<Page<NotificationItem>> {
    const endpoint = '/repos/' + segment(owner) + '/' + segment(repo) + '/notifications';
    const query: string[] = [kv('type', 'all')];
    if (unreadOnly) {
      query.push(kv('unread', true));
    } else {
      query.push(kv('unread', false));
    }
    const spec = new RequestSpec(HttpMethod.GET, endpoint, query, false, true);
    const res = await this.http.request(spec, cancel);
    const parsed = parseObject(res, endpoint);
    const list = listFrom(parsed);
    const items: NotificationItem[] = [];
    for (const dto of list) {
      items.push(mapNotification(dto, owner + '/' + repo));
    }
    return new Page<NotificationItem>(items, request, undefined);
  }

  async markNotificationsRead(owner: string, repo: string, ids: string[],
    cancel?: CancellationSignal): Promise<void> {
    if (ids.length === 0) {
      return;
    }
    const endpoint = '/repos/' + segment(owner) + '/' + segment(repo) + '/notifications';
    const spec = new RequestSpec(HttpMethod.PUT, endpoint, [kv('ids', ids.join(','))], false, true);
    await this.http.request(spec, cancel);
  }
}
