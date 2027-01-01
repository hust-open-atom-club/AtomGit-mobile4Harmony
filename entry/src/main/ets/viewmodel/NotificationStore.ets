import { ApiError } from '../common/ApiError';
import { CancellationSignal } from '../common/Cancellation';
import { DEFAULT_PER_PAGE, OffsetPageRequest, Page, PageRequest } from '../common/Pager';
import { CancelToken } from '../network/HttpClient';
import { NotificationItem } from '../model/CollaborationEntities';
import { RepoSummary } from '../model/Entities';
import { NotificationRepository } from '../repository/Ports';

export const NOTIFICATION_CONCURRENCY: number = 4;
export const NOTIFICATION_MAX_REPOS: number = 20;

export enum NotificationFilter {
  Unread = 'unread',
  All = 'all',
}

class RepoRef {
  readonly owner: string;
  readonly repo: string;

  constructor(owner: string, repo: string) {
    this.owner = owner;
    this.repo = repo;
  }
}

class ScopeResult {
  readonly key: string;
  readonly items: NotificationItem[];
  readonly next: OffsetPageRequest | undefined;
  readonly failed: boolean;

  constructor(key: string, items: NotificationItem[], next: OffsetPageRequest | undefined, failed: boolean) {
    this.key = key;
    this.items = items;
    this.next = next;
    this.failed = failed;
  }
}

function repoRef(fullName: string): RepoRef | undefined {
  const slash = fullName.indexOf('/');
  if (slash <= 0 || slash >= fullName.length - 1) {
    return undefined;
  }
  return new RepoRef(fullName.substring(0, slash), fullName.substring(slash + 1));
}

function errorText(err: Object): string {
  if (err instanceof ApiError) {
    return err.toUserMessage();
  }
  return '操作失败，请稍后重试';
}

function itemKey(item: NotificationItem): string {
  return item.repository + '|' + item.id;
}

function withUnread(item: NotificationItem, unread: boolean): NotificationItem {
  return new NotificationItem(item.id, item.repository, item.subjectType, item.title,
    unread, item.updatedAt, item.target, item.targetKind);
}

function sortItems(items: NotificationItem[]): NotificationItem[] {
  const copy = items.slice();
  copy.sort((a: NotificationItem, b: NotificationItem) => b.updatedAt.localeCompare(a.updatedAt));
  return copy;
}

@ObservedV2
export class NotificationStore {
  @Trace items: NotificationItem[] = [];
  @Trace loading: boolean = false;
  @Trace loadingMore: boolean = false;
  @Trace hasMore: boolean = false;
  @Trace ready: boolean = false;
  @Trace errorMessage: string = '';
  @Trace failedRepoCount: number = 0;
  @Trace filter: NotificationFilter = NotificationFilter.Unread;
  @Trace repoFilter: string = '';
  @Trace markingRead: boolean = false;
  @Trace lastUpdatedAt: number = 0;

  private readonly dataSource: NotificationRepository;
  private repos: RepoSummary[] = [];
  private accountKey: string = '';
  private generation: number = 0;
  private cancelToken: CancelToken | undefined = undefined;
  private loadInFlight: Promise<void> | undefined = undefined;
  private nextByRepo: Map<string, OffsetPageRequest> = new Map<string, OffsetPageRequest>();
  private failedRepoKeys: Set<string> = new Set<string>();
  // 已读回执与在途列表请求解耦：账号重置时递增代数并取消回执，确认已读集合用于过滤迟到的旧快照
  private accountEpoch: number = 0;
  private mutationCancelToken: CancelToken | undefined = undefined;
  private confirmedReadIds: Set<string> = new Set<string>();

  constructor(dataSource: NotificationRepository) {
    this.dataSource = dataSource;
  }

  initialize(accountId: string, repos: RepoSummary[]): void {
    const nextAccount = accountId.trim();
    if (nextAccount === this.accountKey && this.repoKey(repos) === this.repoKey(this.repos)) {
      return;
    }
    this.cancelPending();
    this.accountKey = nextAccount;
    this.repos = repos.slice(0, NOTIFICATION_MAX_REPOS);
    this.items = [];
    this.nextByRepo.clear();
    this.failedRepoKeys.clear();
    this.confirmedReadIds.clear();
    this.hasMore = false;
    this.ready = false;
    this.errorMessage = '';
    this.failedRepoCount = 0;
    this.repoFilter = '';
  }

  private repoKey(repos: RepoSummary[]): string {
    const names: string[] = [];
    for (const repo of repos) {
      names.push(repo.fullName);
    }
    return names.join('|');
  }

  scopeRepos(): RepoSummary[] {
    return this.repos.slice();
  }

  async load(): Promise<void> {
    const inFlight = this.loadInFlight;
    if (inFlight !== undefined) {
      return await inFlight;
    }
    return await this.trackLoad(this.performLoad());
  }

  async refresh(): Promise<void> {
    return await this.trackLoad(this.performLoad());
  }

  private trackLoad(task: Promise<void>): Promise<void> {
    this.loadInFlight = task;
    return task.then(() => {
      if (this.loadInFlight === task) {
        this.loadInFlight = undefined;
      }
    }, (err: Error) => {
      if (this.loadInFlight === task) {
        this.loadInFlight = undefined;
      }
      throw err;
    });
  }

  async setFilter(filter: NotificationFilter): Promise<void> {
    if (this.filter === filter) {
      return;
    }
    this.filter = filter;
    await this.trackLoad(this.performLoad());
  }

  setRepoFilter(fullName: string): void {
    this.repoFilter = fullName;
  }

  visibleItems(): NotificationItem[] {
    if (this.repoFilter.length === 0) {
      return this.items.slice();
    }
    const filtered: NotificationItem[] = [];
    for (const item of this.items) {
      if (item.repository === this.repoFilter) {
        filtered.push(item);
      }
    }
    return filtered;
  }

  activeRepositories(): string[] {
    const names: string[] = [];
    for (const item of this.items) {
      if (item.repository.length > 0 && names.indexOf(item.repository) < 0) {
        names.push(item.repository);
      }
    }
    return names;
  }

  unreadCount(): number {
    let count = 0;
    for (const item of this.items) {
      if (item.unread) {
        count++;
      }
    }
    return count;
  }

  unreadCountFor(repository: string): number {
    let count = 0;
    for (const item of this.items) {
      if (item.unread && item.repository === repository) {
        count++;
      }
    }
    return count;
  }

  totalCount(): number {
    return this.items.length;
  }

  hasPartialFailure(): boolean {
    return this.failedRepoCount > 0;
  }

  private isCurrent(generation: number): boolean {
    return this.generation === generation;
  }

  private async performLoad(): Promise<void> {
    this.generation++;
    const generation = this.generation;
    const previous = this.cancelToken;
    if (previous !== undefined) {
      previous.cancel();
    }
    const token = new CancelToken();
    this.cancelToken = token;
    this.loading = true;
    this.loadingMore = false;
    const collected: NotificationItem[] = [];
    const nextMap = new Map<string, OffsetPageRequest>();
    const failed = new Set<string>();
    const repos = this.repos.slice();
    const unreadOnly = this.filter === NotificationFilter.Unread;
    for (let start = 0; start < repos.length; start += NOTIFICATION_CONCURRENCY) {
      const batch = repos.slice(start, start + NOTIFICATION_CONCURRENCY);
      const tasks: Promise<ScopeResult>[] = [];
      for (const repo of batch) {
        const key = repo.owner + '/' + repo.name;
        tasks.push(this.fetchScope(repo.owner, repo.name, key, new OffsetPageRequest(),
          unreadOnly, token, generation));
      }
      const results = await Promise.all(tasks);
      if (!this.isCurrent(generation)) {
        return;
      }
      for (const r of results) {
        if (r.failed) {
          failed.add(r.key);
        } else {
          failed.delete(r.key);
          for (const item of r.items) {
            collected.push(item);
          }
          if (r.next !== undefined) {
            nextMap.set(r.key, r.next);
          }
        }
      }
    }
    if (!this.isCurrent(generation)) {
      return;
    }
    this.items = this.dedupe(this.reconcileConfirmedRead(collected));
    this.nextByRepo = nextMap;
    this.hasMore = nextMap.size > 0;
    this.failedRepoKeys = failed;
    this.failedRepoCount = failed.size;
    this.errorMessage = repos.length > 0 && failed.size === repos.length && this.items.length === 0
      ? '通知加载失败，请稍后重试' : '';
    this.loading = false;
    this.ready = true;
    this.lastUpdatedAt = Date.now();
  }

  async loadMore(): Promise<void> {
    if (this.loading || this.loadingMore || !this.hasMore || this.nextByRepo.size === 0) {
      return;
    }
    const generation = this.generation;
    const token = this.cancelToken === undefined ? new CancelToken() : this.cancelToken;
    this.cancelToken = token;
    this.loadingMore = true;
    const snapshot = new Map<string, OffsetPageRequest>(this.nextByRepo);
    const nextMap = new Map<string, OffsetPageRequest>(this.nextByRepo);
    const failed = new Set<string>(this.failedRepoKeys);
    const keys: string[] = [];
    snapshot.forEach((_req: OffsetPageRequest, key: string) => {
      keys.push(key);
    });
    const unreadOnly = this.filter === NotificationFilter.Unread;
    const collected: NotificationItem[] = [];
    for (let start = 0; start < keys.length; start += NOTIFICATION_CONCURRENCY) {
      const batch = keys.slice(start, start + NOTIFICATION_CONCURRENCY);
      const tasks: Promise<ScopeResult>[] = [];
      for (const key of batch) {
        const request = snapshot.get(key);
        const ref = repoRef(key);
        if (request === undefined || ref === undefined) {
          continue;
        }
        tasks.push(this.fetchScope(ref.owner, ref.repo, key, request, unreadOnly, token, generation));
      }
      const results = await Promise.all(tasks);
      if (!this.isCurrent(generation)) {
        return;
      }
      for (const r of results) {
        if (r.failed) {
          failed.add(r.key);
        } else {
          failed.delete(r.key);
          nextMap.delete(r.key);
          if (r.next !== undefined) {
            nextMap.set(r.key, r.next);
          }
          for (const item of r.items) {
            collected.push(item);
          }
        }
      }
    }
    if (!this.isCurrent(generation)) {
      return;
    }
    this.items = this.dedupe(this.reconcileConfirmedRead(this.items.concat(collected)));
    this.nextByRepo = nextMap;
    this.hasMore = nextMap.size > 0;
    this.failedRepoKeys = failed;
    this.failedRepoCount = failed.size;
    if (failed.size === 0) {
      this.errorMessage = '';
    }
    this.loadingMore = false;
  }

  private async fetchScope(owner: string, repo: string, key: string, request: OffsetPageRequest,
    unreadOnly: boolean, token: CancelToken, generation: number): Promise<ScopeResult> {
    try {
      const page = await this.dataSource.notifications(owner, repo, request, unreadOnly, token);
      if (!this.isCurrent(generation) || token.isCanceled()) {
        return new ScopeResult(key, [], undefined, false);
      }
      const next = page.nextRequest instanceof OffsetPageRequest ? page.nextRequest : undefined;
      return new ScopeResult(key, page.items, next, false);
    } catch (err) {
      if (!this.isCurrent(generation)) {
        return new ScopeResult(key, [], undefined, false);
      }
      return new ScopeResult(key, [], undefined, true);
    }
  }

  private dedupe(items: NotificationItem[]): NotificationItem[] {
    const seen: Set<string> = new Set<string>();
    const unique: NotificationItem[] = [];
    for (const item of items) {
      const key = itemKey(item);
      if (seen.has(key)) {
        continue;
      }
      seen.add(key);
      unique.push(item);
    }
    return sortItems(unique);
  }

  async markRead(item: NotificationItem): Promise<boolean> {
    if (this.markingRead || !item.unread || item.id.length === 0) {
      return false;
    }
    const ref = repoRef(item.repository);
    if (ref === undefined) {
      return false;
    }
    const epoch = this.accountEpoch;
    const cancelToken = this.mutationToken();
    this.markingRead = true;
    this.errorMessage = '';
    try {
      await this.dataSource.markNotificationsRead(ref.owner, ref.repo, [item.id], cancelToken);
      if (epoch !== this.accountEpoch || cancelToken.isCanceled()) {
        return false;
      }
      this.applyRead(item.repository, [item.id]);
      return true;
    } catch (err) {
      if (epoch !== this.accountEpoch) {
        return false;
      }
      this.errorMessage = errorText(err as Object);
      return false;
    } finally {
      if (epoch === this.accountEpoch) {
        this.markingRead = false;
      }
    }
  }

  async markAllRead(): Promise<number> {
    if (this.markingRead) {
      return 0;
    }
    const groups = new Map<string, string[]>();
    for (const item of this.items) {
      if (!item.unread || item.id.length === 0) {
        continue;
      }
      if (this.repoFilter.length > 0 && item.repository !== this.repoFilter) {
        continue;
      }
      if (repoRef(item.repository) === undefined) {
        continue;
      }
      const existing = groups.get(item.repository);
      if (existing === undefined) {
        groups.set(item.repository, [item.id]);
      } else {
        existing.push(item.id);
      }
    }
    const repoNames: string[] = [];
    groups.forEach((_ids: string[], repository: string) => {
      repoNames.push(repository);
    });
    if (repoNames.length === 0) {
      return 0;
    }
    const epoch = this.accountEpoch;
    const cancelToken = this.mutationToken();
    this.markingRead = true;
    this.errorMessage = '';
    let marked = 0;
    try {
      for (const repository of repoNames) {
        if (epoch !== this.accountEpoch || cancelToken.isCanceled()) {
          break;
        }
        const ref = repoRef(repository);
        const ids = groups.get(repository);
        if (ref === undefined || ids === undefined || ids.length === 0) {
          continue;
        }
        try {
          await this.dataSource.markNotificationsRead(ref.owner, ref.repo, ids, cancelToken);
          if (epoch !== this.accountEpoch || cancelToken.isCanceled()) {
            break;
          }
          this.applyRead(repository, ids);
          marked += ids.length;
        } catch (err) {
          if (epoch !== this.accountEpoch) {
            break;
          }
          this.errorMessage = errorText(err as Object);
        }
      }
    } finally {
      if (epoch === this.accountEpoch) {
        this.markingRead = false;
      }
    }
    return marked;
  }

  private mutationToken(): CancelToken {
    if (this.mutationCancelToken === undefined || this.mutationCancelToken.isCanceled()) {
      this.mutationCancelToken = new CancelToken();
    }
    return this.mutationCancelToken;
  }

  private applyRead(repository: string, ids: string[]): void {
    for (const id of ids) {
      this.confirmedReadIds.add(repository + '|' + id);
    }
    const updated: NotificationItem[] = [];
    for (const item of this.items) {
      if (item.repository === repository && ids.indexOf(item.id) >= 0 && item.unread) {
        updated.push(withUnread(item, false));
      } else {
        updated.push(item);
      }
    }
    if (this.filter === NotificationFilter.Unread) {
      const remaining: NotificationItem[] = [];
      for (const item of updated) {
        if (item.unread) {
          remaining.push(item);
        }
      }
      this.items = remaining;
      // 已读项从服务端未读集合移除后页码前移，该仓库续页重置回第 1 页（本地去重兜底）
      if (this.nextByRepo.has(repository)) {
        const prev = this.nextByRepo.get(repository);
        const perPage = prev === undefined ? DEFAULT_PER_PAGE : prev.perPage;
        this.nextByRepo.set(repository, new OffsetPageRequest(1, perPage));
      }
      this.hasMore = this.nextByRepo.size > 0;
      return;
    }
    this.items = updated;
  }

  private reconcileConfirmedRead(items: NotificationItem[]): NotificationItem[] {
    if (this.confirmedReadIds.size === 0) {
      return items;
    }
    const out: NotificationItem[] = [];
    for (const item of items) {
      if (!this.confirmedReadIds.has(itemKey(item))) {
        out.push(item);
      } else if (this.filter !== NotificationFilter.Unread) {
        out.push(withUnread(item, false));
      }
    }
    return out;
  }

  cancelPending(): void {
    this.generation++;
    this.accountEpoch++;
    const token = this.cancelToken;
    if (token !== undefined) {
      token.cancel();
    }
    this.cancelToken = undefined;
    const mutationToken = this.mutationCancelToken;
    if (mutationToken !== undefined) {
      mutationToken.cancel();
    }
    this.mutationCancelToken = undefined;
    this.loading = false;
    this.loadingMore = false;
    this.markingRead = false;
    this.loadInFlight = undefined;
  }
}

class EmptyNotificationRepository implements NotificationRepository {
  async notifications(owner: string, repo: string, request: PageRequest,
    unreadOnly: boolean, cancel?: CancellationSignal): Promise<Page<NotificationItem>> {
    return Page.empty<NotificationItem>(request);
  }

  async markNotificationsRead(owner: string, repo: string, ids: string[]): Promise<void> {
  }
}

export class EmptyNotificationStore extends NotificationStore {
  constructor() {
    super(new EmptyNotificationRepository());
  }
}
