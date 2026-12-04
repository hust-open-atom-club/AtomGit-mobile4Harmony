import { DisplayMetrics } from '../../common/DisplayMetrics';
import { snack } from '../../common/Toast';
import { NotificationItem } from '../../model/CollaborationEntities';
import {
  EmptyNotificationStore,
  NOTIFICATION_CONCURRENCY,
  NotificationFilter,
  NotificationStore
} from '../../viewmodel/NotificationStore';
import { EmptySessionStore } from '../../viewmodel/EmptySessionStore';
import { SessionStore } from '../../viewmodel/SessionStore';
import { AppTopBar, AppTopBarAction } from '../../components/AppTopBar';
import { Dimens, FontSize, Motion, Radius } from '../../components/DesignTokens';
import { GlassCard } from '../../components/GlassCard';
import { TAB_BAR_CONTENT_INSET } from '../../components/NavigationMetrics';
import { EmptyView, ErrorView } from '../../components/StatusViews';

@ComponentV2
export struct NotificationPage {
  @Param store: NotificationStore = new EmptyNotificationStore();
  @Param session: SessionStore = new EmptySessionStore();
  @Param onOpenTarget: (item: NotificationItem) => void = () => {};

  @Local metrics: DisplayMetrics = DisplayMetrics.instance();
  @Local appeared: boolean = false;
  @Local barScrolled: boolean = false;

  private readonly segmentLabels: string[] = ['Unread', 'All'];

  aboutToAppear(): void {
    this.getUIContext().animateTo({ duration: Motion.slow, curve: Curve.Friction }, () => {
      this.appeared = true;
    });
    this.initialize();
  }

  aboutToDisappear(): void {
    this.store.cancelPending();
  }

  @Monitor('session.user')
  onAccountChanged(): void {
    this.initialize();
  }

  @Monitor('session.repos')
  onReposChanged(): void {
    this.initialize();
  }

  private initialize(): void {
    const user = this.session.user;
    if (user === undefined) {
      return;
    }
    this.store.initialize(user.accountId, this.session.repos);
    if (this.session.repos.length > 0 && !this.store.ready) {
      this.store.load();
    }
  }

  private topBarActions(): AppTopBarAction[] {
    const refresh: AppTopBarAction = new AppTopBarAction(
      $r('sys.symbol.arrow_clockwise'), 'refresh');
    const actions: AppTopBarAction[] = [refresh];
    if (this.store.unreadCount() > 0) {
      actions.push(new AppTopBarAction($r('sys.symbol.checkmark_circle'), 'mark_all_read'));
    }
    return actions;
  }

  private handleBarAction(index: number): void {
    if (index === 0) {
      this.refresh();
      return;
    }
    this.markAll();
  }

  private handleSegmentSelect(index: number): void {
    this.store.setFilter(index === 0 ? NotificationFilter.Unread : NotificationFilter.All);
  }

  private async refresh(): Promise<void> {
    await this.store.refresh();
  }

  private async markAll(): Promise<void> {
    const marked: number = await this.store.markAllRead();
    if (marked > 0) {
      snack(this.getUIContext(), 'Marked ' + marked.toString() + ' as read');
    } else if (this.store.errorMessage.length > 0) {
      snack(this.getUIContext(), this.store.errorMessage);
    }
  }

  private async markRead(item: NotificationItem): Promise<void> {
    const ok: boolean = await this.store.markRead(item);
    if (!ok && this.store.errorMessage.length > 0) {
      snack(this.getUIContext(), this.store.errorMessage);
    }
  }

  private repoShortName(fullName: string): string {
    const slash = fullName.indexOf('/');
    return slash >= 0 && slash < fullName.length - 1 ? fullName.substring(slash + 1) : fullName;
  }

  private typeLabel(item: NotificationItem): string {
    const type = item.subjectType.toLowerCase();
    if (type.indexOf('issue') >= 0) {
      return 'Issue';
    }
    if (type.indexOf('merge_request') >= 0 || type.indexOf('pull') >= 0) {
      return 'Pull request';
    }
    if (type.indexOf('commit') >= 0) {
      return 'Commit';
    }
    if (type.indexOf('note') >= 0 || type.indexOf('comment') >= 0) {
      return 'Comment';
    }
    if (type.indexOf('release') >= 0) {
      return 'Release';
    }
    return item.subjectType.length > 0 ? item.subjectType : 'Notification';
  }

  private timeText(value: string): string {
    if (value.length === 0) {
      return '';
    }
    const time = new Date(value).getTime();
    if (Number.isNaN(time)) {
      return '';
    }
    const diff = Date.now() - time;
    if (diff < 0) {
      return '';
    }
    if (diff < 60000) {
      return 'Just now';
    }
    if (diff < 3600000) {
      return Math.floor(diff / 60000).toString() + ' min ago';
    }
    if (diff < 86400000) {
      return Math.floor(diff / 3600000).toString() + ' hr ago';
    }
    if (diff < 604800000) {
      return Math.floor(diff / 86400000).toString() + ' d ago';
    }
    const date = new Date(value);
    return (date.getMonth() + 1).toString() + '/' + date.getDate().toString();
  }

  private emptyText(): string {
    if (this.store.scopeRepos().length === 0) {
      return 'No repositories loaded yet. Refresh the list on the Mine tab.';
    }
    if (this.store.repoFilter.length > 0) {
      return this.store.filter === NotificationFilter.Unread
        ? 'No unread notifications in this repository'
        : 'No notifications in this repository';
    }
    return this.store.filter === NotificationFilter.Unread ? 'No unread notifications' : 'No notifications';
  }

  @Builder
  summaryCard(): void {
    GlassCard({
      cardPadding: {
        left: Dimens.lg, right: Dimens.lg, top: Dimens.md, bottom: Dimens.md
      }
    }) {
      Row({ space: Dimens.lg }) {
        Column({ space: 2 }) {
          Text(this.store.unreadCount().toString())
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ag_accent'))
          Text('Unread')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.ag_text_tertiary'))
        }
        .alignItems(HorizontalAlign.Start)

        Column({ space: 2 }) {
          Text(this.store.totalCount().toString())
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ag_text_primary'))
          Text(this.store.filter === NotificationFilter.Unread ? 'Unread loaded' : 'All loaded')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.ag_text_tertiary'))
        }
        .alignItems(HorizontalAlign.Start)

        Blank()

        if (this.store.unreadCount() > 0) {
          Button(this.store.markingRead ? 'Working...' : 'Mark all read')
            .fontSize(FontSize.caption)
            .height(34)
            .padding({ left: Dimens.md, right: Dimens.md })
            .borderRadius(Radius.chip)
            .backgroundColor($r('app.color.ag_accent_soft'))
            .fontColor($r('app.color.ag_accent'))
            .enabled(!this.store.markingRead)
            .onClick(() => {
              this.markAll();
            })
            .id('notification_mark_all')
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  repoChip(label: string, repository: string, count: number): void {
    Text(count > 0 ? label + ' · ' + count.toString() : label)
      .fontSize(FontSize.caption)
      .fontColor(this.store.repoFilter === repository
        ? $r('app.color.ag_text_on_accent') : $r('app.color.ag_text_secondary'))
      .padding({ left: Dimens.md, right: Dimens.md, top: 7, bottom: 7 })
      .borderRadius(Radius.chip)
      .backgroundColor(this.store.repoFilter === repository
        ? $r('app.color.ag_accent') : $r('app.color.ag_surface'))
      .border({ width: 1, color: $r('app.color.ag_separator') })
      .onClick(() => {
        this.store.setRepoFilter(repository);
      })
      .id('notification_repo_' + (repository.length === 0 ? 'all' : repository))
  }

  @Builder
  repoFilters(): void {
    if (this.store.activeRepositories().length > 0) {
      Scroll() {
        Row({ space: Dimens.sm }) {
          this.repoChip('All repositories', '', this.store.unreadCount())
          ForEach(this.store.activeRepositories(), (repository: string) => {
            this.repoChip(this.repoShortName(repository), repository,
              this.store.unreadCountFor(repository))
          }, (repository: string) => repository)
        }
        .padding({ left: Dimens.xs, right: Dimens.xs, top: 2, bottom: 2 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .id('notification_repo_filters')
    }
  }

  @Builder
  partialNotice(): void {
    Row({ space: Dimens.sm }) {
      SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
        .fontSize(14)
        .fontColor([$r('app.color.ag_warning')])
      Text(this.store.failedRepoCount.toString() + ' repositories failed to load, results may be incomplete')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.ag_text_secondary'))
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ top: Dimens.sm, bottom: Dimens.sm })
  }

  @Builder
  itemRow(item: NotificationItem): void {
    Row({ space: Dimens.md }) {
      Circle()
        .width(8)
        .height(8)
        .fill(item.unread ? $r('app.color.ag_accent') : $r('app.color.ag_separator'))
        .margin({ top: 6 })

      Column({ space: 6 }) {
        Row({ space: Dimens.sm }) {
          Text(this.typeLabel(item))
            .fontSize(10)
            .fontColor($r('app.color.ag_accent'))
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(Radius.chip)
            .backgroundColor($r('app.color.ag_accent_soft'))
          Blank()
          Text(this.timeText(item.updatedAt))
            .fontSize(10)
            .fontColor($r('app.color.ag_text_tertiary'))
        }
        .width('100%')

        Text(item.title.length > 0 ? item.title : '(No content)')
          .fontSize(FontSize.body)
          .fontWeight(item.unread ? FontWeight.Medium : FontWeight.Regular)
          .fontColor($r('app.color.ag_text_primary'))
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: Dimens.xs }) {
          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(12)
            .fontColor([$r('app.color.ag_text_tertiary')])
          Text(item.repository)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.ag_text_tertiary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .onClick(() => {
        if (item.target !== undefined) {
          this.onOpenTarget(item);
        }
      })

      if (item.unread) {
        Text('Mark as read')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.ag_accent'))
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(Radius.chip)
          .backgroundColor($r('app.color.ag_accent_soft'))
          .enabled(!this.store.markingRead)
          .onClick(() => {
            this.markRead(item);
          })
          .id('notification_mark_read_' + item.id)
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: Dimens.md, bottom: Dimens.md })
    .id('notification_item_' + item.repository + '_' + item.id)
  }

  @Builder
  itemsCard(): void {
    GlassCard({
      cardPadding: {
        left: Dimens.lg, right: Dimens.lg, top: 0, bottom: 0
      }
    }) {
      Column() {
        if (this.store.hasPartialFailure()) {
          this.partialNotice()
        }
        ForEach(this.store.visibleItems(), (item: NotificationItem, index: number) => {
          if (index > 0) {
            Divider()
              .color($r('app.color.ag_separator'))
          }
          this.itemRow(item)
        }, (item: NotificationItem) => item.repository + '|' + item.id)
      }
      .width('100%')
    }
  }

  @Builder
  loadingRow(): void {
    Row({ space: Dimens.sm }) {
      LoadingProgress()
        .width(18)
        .height(18)
        .color($r('app.color.ag_accent'))
      Text('Aggregating notifications from selected repositories')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.ag_text_secondary'))
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ top: Dimens.xxl, bottom: Dimens.xxl })
  }

  @Builder
  errorBlock(): void {
    Column({ space: Dimens.md }) {
      ErrorView({
        message: this.store.errorMessage,
        viewId: 'notification_error'
      })
      Button('Retry')
        .fontSize(FontSize.caption)
        .height(32)
        .backgroundColor($r('app.color.ag_accent_soft'))
        .fontColor($r('app.color.ag_accent'))
        .onClick(() => {
          this.refresh();
        })
        .id('notification_retry')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      List({ space: Dimens.md }) {
        ListItem() {
          Column() {
            Blank()
              .width('100%')
              .height(this.metrics.topInsetVp + AppTopBar.totalHeight(true) + Dimens.sm)
          }
          .width('100%')
        }

        ListItem() {
          this.summaryCard()
        }

        ListItem() {
          this.repoFilters()
        }

        if (this.store.loading && this.store.totalCount() === 0) {
          ListItem() {
            this.loadingRow()
          }
        } else if (this.store.errorMessage.length > 0 && this.store.totalCount() === 0) {
          ListItem() {
            this.errorBlock()
          }
        } else if (this.store.visibleItems().length === 0) {
          ListItem() {
            EmptyView({
              text: this.emptyText(),
              symbol: $r('sys.symbol.bell'),
              viewId: 'notification_empty'
            })
          }
        } else {
          ListItem() {
            this.itemsCard()
          }
        }

        ListItem() {
          Text('Recent ' + this.store.scopeRepos().length.toString()
            + ' repositories only, concurrency limit ' + NOTIFICATION_CONCURRENCY.toString())
            .fontSize(10)
            .fontColor($r('app.color.ag_text_tertiary'))
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: Dimens.sm, bottom: Dimens.xl })
        }
        .margin({
          bottom: TAB_BAR_CONTENT_INSET + this.metrics.bottomInsetVp
            + this.metrics.desktopDockInset() + Dimens.sm
        })
      }
      .width('100%')
      .height('100%')
      .padding({ left: Dimens.lg, right: Dimens.lg })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .onScrollIndex((_start: number, _end: number, offset: number) => {
        const next: boolean = offset > 8;
        if (next !== this.barScrolled) {
          this.barScrolled = next;
        }
      })
      .id('notification_list')

      AppTopBar({
        title: 'Notifications',
        subtitle: this.session.user === undefined ? '' : '@' + this.session.user.login,
        actions: this.topBarActions(),
        segments: this.segmentLabels,
        segmentIndex: this.store.filter === NotificationFilter.Unread ? 0 : 1,
        scrolled: this.barScrolled,
        onSegmentSelect: (index: number): void => {
          this.handleSegmentSelect(index);
        },
        onAction: (index: number): void => {
          this.handleBarAction(index);
        }
      })
    }
    .width('100%')
    .height('100%')
    .linearGradient({
      angle: 180,
      colors: [[$r('app.color.ag_hero_start'), 0], [$r('app.color.ag_background'), 0.45]]
    })
    .id('notification_page')
  }
}
