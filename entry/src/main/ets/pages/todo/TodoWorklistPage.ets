import { LengthMetrics } from '@kit.ArkUI';
import {
  hdsMaterial,
  HdsNavDestination,
  HdsNavDestinationTitleMode,
  HdsNavigationMenuContentOptions,
  HdsNavigationMenuItemOptions,
  ScrollEffectType
} from '@kit.UIDesignKit';

import { DisplayMetrics } from '../../common/DisplayMetrics';
import { Dimens, FontSize, Radius } from '../../components/DesignTokens';
import { EmptyView, ErrorView } from '../../components/StatusViews';
import { TodoFilterSheet } from '../../components/TodoFilterSheet';
import { TodoWorkItemRow } from '../../components/TodoWorkItemRow';
import { PullRequestDetailEntry } from '../../navigation/AppRoute';
import {
  TodoFilter,
  TodoListItem,
  TodoListKind,
  TodoRelation,
  todoListTitle,
  todoRowKey
} from '../../model/TodoWorkbench';
import { EmptySessionStore } from '../../viewmodel/EmptySessionStore';
import { LoadState, SessionStore } from '../../viewmodel/SessionStore';
import { EmptyTodoWorklistStore, TodoWorklistStore } from '../../viewmodel/TodoWorklistStore';

@ComponentV2
export struct TodoWorklistPage {
  @Param kind: TodoListKind = TodoListKind.Issues;
  @Param store: TodoWorklistStore = new EmptyTodoWorklistStore(TodoListKind.Issues);
  @Param session: SessionStore = new EmptySessionStore();
  @Param onBack: () => void = (): void => {};
  @Param onOpenItem: (item: TodoListItem, entry: PullRequestDetailEntry) => void =
    (_item: TodoListItem, _entry: PullRequestDetailEntry): void => {};

  @Local showFilter: boolean = false;
  @Local metrics: DisplayMetrics = DisplayMetrics.instance();
  @Local initializing: boolean = false;
  @Local repositoryDiscoveryIncomplete: boolean = false;

  private readonly contentScroller: Scroller = new Scroller();
  private initializationRevision: number = 0;
  private visible: boolean = false;
  private reposChangePending: boolean = false;

  aboutToAppear(): void {
    this.visible = true;
    this.initialize(true);
  }

  aboutToDisappear(): void {
    this.visible = false;
    this.initializationRevision++;
    this.initializing = false;
    this.reposChangePending = false;
    this.store.cancelPending();
  }

  @Monitor('session.user')
  onAccountChanged(): void {
    this.initializationRevision++;
    this.initializing = false;
    this.reposChangePending = false;
    this.repositoryDiscoveryIncomplete = false;
    this.store.cancelPending();
    this.initialize();
  }

  @Monitor('session.repos.length')
  onReposChanged(): void {
    if (this.initializing) {
      this.reposChangePending = true;
      return;
    }
    this.initialize();
  }

  private async initialize(refresh: boolean = false): Promise<void> {
    const user = this.session.user;
    if (this.initializing || !this.visible || user === undefined) {
      return;
    }
    const revision = ++this.initializationRevision;
    this.initializing = true;
    try {
      this.store.bindAccount(user.accountId, user.login);
      while (this.session.hasMoreRepos) {
        const before = this.session.repos.length;
        await this.session.loadRepos();
        if (!this.isInitializationCurrent(revision, user.accountId)) {
          return;
        }
        if (this.session.repos.length === before) {
          break;
        }
      }
      this.repositoryDiscoveryIncomplete = this.session.hasMoreRepos;
      this.store.initialize(user.accountId, user.login, this.session.repos);
      if (refresh) {
        await this.store.refresh();
      } else {
        await this.store.loadIfNeeded();
      }
    } finally {
      if (revision === this.initializationRevision) {
        this.initializing = false;
        if (this.reposChangePending && this.visible) {
          this.reposChangePending = false;
          this.initialize();
        }
      }
    }
  }

  private isInitializationCurrent(revision: number, accountId: string): boolean {
    const user = this.session.user;
    return this.visible && revision === this.initializationRevision
      && user !== undefined && user.accountId === accountId;
  }

  private filterMenu(): HdsNavigationMenuContentOptions | undefined {
    const item: HdsNavigationMenuItemOptions = {
      content: {
        icon: $r('sys.symbol.slider_horizontal_2'),
        componentId: 'todo_filter_menu',
        action: (): void => {
          this.showFilter = true;
        }
      }
    };
    const items: HdsNavigationMenuItemOptions[] = [item];
    return { value: items, maxCount: 1 };
  }

  private emptyText(): string {
    if (this.store.filter === TodoFilter.OwnedProjects && this.store.ownedRepoCount === 0) {
      return '没有找到你拥有的项目';
    }
    return '这个筛选下暂时没有事项';
  }

  private async selectFilter(filter: TodoFilter): Promise<void> {
    await this.store.selectFilter(filter);
  }

  private entryFor(item: TodoListItem): PullRequestDetailEntry {
    if (this.store.filter === TodoFilter.ToReview) {
      return PullRequestDetailEntry.Files;
    }
    if (this.store.filter === TodoFilter.ToApprove) {
      return PullRequestDetailEntry.Overview;
    }
    if (item.relations.indexOf(TodoRelation.ReviewRequested) >= 0
      && item.relations.indexOf(TodoRelation.ApprovalRequested) < 0) {
      return PullRequestDetailEntry.Files;
    }
    return PullRequestDetailEntry.Overview;
  }

  @Builder
  filterOverlay(): void {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Color.Black)
        .opacity(0.28)
        .onClick(() => {
          this.showFilter = false;
        })

      TodoFilterSheet({
        kind: this.kind,
        selected: this.store.filter,
        onSelect: (filter: TodoFilter) => {
          this.selectFilter(filter);
        },
        onClose: () => {
          this.showFilter = false;
        }
      })
        .padding({ bottom: this.metrics.bottomInsetVp })
        .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 24 })))
    }
    .width('100%')
    .height('100%')
    .id('todo_filter_overlay')
  }

  @Builder
  repositoryDiscoveryWarning(): void {
    if (this.repositoryDiscoveryIncomplete) {
      Row({ space: Dimens.sm }) {
        Text('部分仓库未能加载，自有项目的结果可能不完整。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.ag_text_secondary'))
          .layoutWeight(1)
        Button('重试')
          .height(36)
          .fontSize(FontSize.caption)
          .backgroundColor($r('app.color.ag_accent_soft'))
          .fontColor($r('app.color.ag_accent'))
          .enabled(!this.initializing)
          .onClick(() => {
            this.initialize(true);
          })
          .id('todo_repository_discovery_retry')
      }
      .width('100%')
      .padding(Dimens.md)
      .backgroundColor($r('app.color.ag_surface'))
      .id('todo_repository_discovery_error')
    }
  }

  @Builder
  partialFailure(): void {
    if (this.store.partialErrorMessage.length > 0) {
      Row({ space: Dimens.sm }) {
        SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
          .fontSize(16)
          .fontColor([$r('app.color.ag_warning')])
        Text(this.store.partialErrorMessage)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.ag_text_secondary'))
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Button('重试')
          .fontSize(FontSize.caption)
          .height(32)
          .backgroundColor($r('app.color.ag_background'))
          .fontColor($r('app.color.ag_accent'))
          .enabled(!this.initializing)
          .onClick(() => {
            this.initialize(true);
          })
          .id('todo_worklist_retry_' + this.kind)
      }
      .width('100%')
      .padding(Dimens.md)
      .borderRadius(Radius.chip)
      .backgroundColor($r('app.color.ag_surface'))
      .border({ width: 1, color: $r('app.color.ag_warning') })
    }
  }

  @Builder
  listContent(): void {
    Refresh({ refreshing: this.store.refreshing || this.initializing }) {
      List({ space: 0, scroller: this.contentScroller }) {
        ListItem() {
          this.partialFailure()
        }
        .padding({ bottom: Dimens.xs })

        if (this.store.items.length === 0) {
          ListItem() {
            EmptyView({
              text: this.emptyText(),
              symbol: this.kind === TodoListKind.Issues
                ? $r('sys.symbol.doc_text') : $r('sys.symbol.checkmark_square'),
              viewId: 'todo_worklist_empty_' + this.kind
            })
          }
        }

        ForEach(this.store.items, (item: TodoListItem, index: number) => {
          ListItem() {
            Column() {
              TodoWorkItemRow({
                item: item,
                onOpen: (selected: TodoListItem) => {
                  this.onOpenItem(selected, this.entryFor(selected));
                }
              })
              if (index < this.store.items.length - 1) {
                Divider()
                  .color($r('app.color.ag_separator'))
                  .margin({ left: 42, right: Dimens.lg })
              }
            }
            .width('100%')
            .backgroundColor($r('app.color.ag_surface'))
          }
        }, (item: TodoListItem, index: number) => {
          return todoRowKey(item) + '\n'
            + (index < this.store.items.length - 1 ? 'more' : 'end');
        })

        if (this.store.loadingMore) {
          ListItem() {
            Row({ space: Dimens.sm }) {
              LoadingProgress()
                .width(18)
                .height(18)
                .color($r('app.color.ag_accent'))
              Text('加载更多')
                .fontSize(FontSize.caption)
                .fontColor($r('app.color.ag_text_tertiary'))
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding(Dimens.lg)
          }
        } else if (this.store.hasMore) {
          ListItem() {
            Button('加载更多')
              .fontSize(FontSize.caption)
              .height(38)
              .backgroundColor($r('app.color.ag_accent_soft'))
              .fontColor($r('app.color.ag_accent'))
              .enabled(!this.initializing)
              .onClick(() => {
                this.store.loadMore();
              })
              .id('todo_worklist_load_more_' + this.kind)
          }
          .width('100%')
          .padding(Dimens.md)
        }
      }
      .width('100%')
      .height('100%')
      .padding({ left: Dimens.lg, right: Dimens.lg, bottom: Dimens.xl })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .onReachEnd(() => {
        if (!this.initializing) {
          this.store.loadMore();
        }
      })
      .id('todo_worklist_' + this.kind)
    }
    .layoutWeight(1)
    .width('100%')
    .onRefreshing(() => {
      this.initialize(true);
    })
    .id('todo_worklist_refresh_' + this.kind)
  }

  @Builder
  pageContent(): void {
    if ((this.store.state === LoadState.Idle || this.store.state === LoadState.Loading)
      && this.store.items.length === 0) {
      Column({ space: Dimens.sm }) {
        LoadingProgress()
          .width(28)
          .height(28)
          .color($r('app.color.ag_accent'))
        Text('正在加载')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.ag_text_secondary'))
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .id('todo_worklist_loading_' + this.kind)
    } else if (this.store.state === LoadState.Error && this.store.items.length === 0) {
      Column({ space: Dimens.md }) {
        ErrorView({
          message: this.store.errorMessage,
          retryable: false,
          viewId: 'todo_worklist_error_' + this.kind
        })
        Button('重试')
          .fontSize(FontSize.body)
          .height(40)
          .backgroundColor($r('app.color.ag_accent'))
          .fontColor($r('app.color.ag_text_on_accent'))
          .enabled(!this.initializing)
          .onClick(() => {
            this.initialize(true);
          })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .padding(Dimens.lg)
    } else {
      this.listContent()
    }
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Column() {
          Blank()
            .width('100%')
            .height(this.metrics.topInsetVp + 56)
          this.repositoryDiscoveryWarning()
          this.pageContent()
        }
        .width('100%')
        .height('100%')

        if (this.showFilter) {
          this.filterOverlay()
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('app.color.ag_background'))
    }
    .titleBar({
      avoidLayoutSafeArea: true,
      style: {
        scrollEffectOpts: {
          enableScrollEffect: true,
          scrollEffectType: ScrollEffectType.GRADIENT_BLUR,
          blurEffectiveStartOffset: LengthMetrics.vp(0),
          blurEffectiveEndOffset: LengthMetrics.vp(0)
        },
        systemMaterialEffect: {
          materialType: hdsMaterial.MaterialType.IMMERSIVE,
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        }
      },
      content: {
        title: {
          mainTitle: todoListTitle(this.kind),
          subTitle: this.store.filterLabel(),
          mainTitleId: 'todo_worklist_title_' + this.kind
        },
        menu: this.filterMenu()
      }
    })
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .bindToScrollable([this.contentScroller])
    .onBackPressed(() => {
      if (this.showFilter) {
        this.showFilter = false;
        return true;
      }
      this.onBack();
      return true;
    })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .width('100%')
    .height('100%')
    .id('todo_worklist_page_' + this.kind)
  }
}
