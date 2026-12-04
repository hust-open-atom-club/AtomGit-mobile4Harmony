import { ApiError } from '../common/ApiError';
import { OffsetPageRequest, Page, PageRequest } from '../common/Pager';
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
  private failedTally: number = 0;

  constructor(dataSource: NotificationRepository) {
    this.dataSource = dataSource;
  }

  initialize(accountId: string, repos: RepoSummary[]): void {
    const nextAccount = accountId.trim();
    const nextKey = this.repoKey(repos);
    if (nextAccount === this.accountKey && nextKey === this.repoKey(this.repos)) {
      return;
    }
    this.cancelPending();
    this.accountKey = nextAccount;
    this.repos = repos.slice(0, NOTIFICATION_MAX_REPOS);
    this.items = [];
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
    const started = this.performLoad();
    this.loadInFlight = started;
    try {
      await started;
    } finally {
      if (this.loadInFlight === started) {
        this.loadInFlight = undefined;
      }
    }
  }

  async refresh(): Promise<void> {
    await this.performLoad();
  }

  async setFilter(filter: NotificationFilter): Promise<void> {
    if (this.filter === filter) {
      return;
    }
    this.filter = filter;
    await this.performLoad();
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
    this.errorMessage = '';
    this.failedTally = 0;
    const collected: NotificationItem[] = [];
    const repos = this.repos;
    const unreadOnly = this.filter === NotificationFilter.Unread;
    for (let start = 0; start < repos.length; start += NOTIFICATION_CONCURRENCY) {
      const batch = repos.slice(start, start + NOTIFICATION_CONCURRENCY);
      const tasks: Promise<void>[] = [];
      for (const repo of batch) {
        tasks.push(this.fetchOne(repo, unreadOnly, token, generation, collected));
      }
      await Promise.all(tasks);
      if (!this.isCurrent(generation)) {
        return;
      }
    }
    if (!this.isCurrent(generation)) {
      return;
    }
    this.items = this.dedupe(collected);
    this.failedRepoCount = this.failedTally;
    this.loading = false;
    this.ready = true;
    this.lastUpdatedAt = Date.now();
  }

  private async fetchOne(repo: RepoSummary, unreadOnly: boolean, token: CancelToken,
    generation: number, collected: NotificationItem[]): Promise<void> {
    try {
      const page = await this.dataSource.notifications(repo.owner, repo.name,
        new OffsetPageRequest(), unreadOnly, token);
      if (!this.isCurrent(generation)) {
        return;
      }
      for (const item of page.items) {
        collected.push(item);
      }
    } catch (err) {
      if (!this.isCurrent(generation)) {
        return;
      }
      this.failedTally++;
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
    if (this.markingRead || !item.unread) {
      return false;
    }
    const ref = repoRef(item.repository);
    if (ref === undefined) {
      return false;
    }
    this.markingRead = true;
    try {
      await this.dataSource.markNotificationsRead(ref.owner, ref.repo, [item.id]);
      this.applyRead(item.repository, [item.id]);
      return true;
    } catch (err) {
      this.errorMessage = errorText(err as Object);
      return false;
    } finally {
      this.markingRead = false;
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
    groups.forEach((ids: string[], repository: string) => {
      repoNames.push(repository);
    });
    if (repoNames.length === 0) {
      return 0;
    }
    this.markingRead = true;
    let marked = 0;
    try {
      for (const repository of repoNames) {
        const ref = repoRef(repository);
        const ids = groups.get(repository);
        if (ref === undefined || ids === undefined || ids.length === 0) {
          continue;
        }
        try {
          await this.dataSource.markNotificationsRead(ref.owner, ref.repo, ids);
          this.applyRead(repository, ids);
          marked += ids.length;
        } catch (err) {
          this.errorMessage = errorText(err as Object);
        }
      }
    } finally {
      this.markingRead = false;
    }
    return marked;
  }

  private applyRead(repository: string, ids: string[]): void {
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
      return;
    }
    this.items = updated;
  }

  cancelPending(): void {
    this.generation++;
    const token = this.cancelToken;
    if (token !== undefined) {
      token.cancel();
    }
    this.cancelToken = undefined;
    this.loading = false;
    this.loadInFlight = undefined;
  }
}

class EmptyNotificationRepository implements NotificationRepository {
  async notifications(owner: string, repo: string, request: PageRequest,
    unreadOnly: boolean): Promise<Page<NotificationItem>> {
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
