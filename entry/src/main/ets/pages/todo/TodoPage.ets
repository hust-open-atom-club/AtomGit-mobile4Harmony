import { common } from '@kit.AbilityKit';

import { DisplayMetrics } from '../../common/DisplayMetrics';
import { EmptySessionStore } from '../../viewmodel/EmptySessionStore';
import { EmptyTodoStore, TodoCategory, TodoScope, TodoStore, scopesForCategory }
  from '../../viewmodel/TodoStore';
import { SessionStore } from '../../viewmodel/SessionStore';
import { RepositoryItemKind, WorkItem } from '../../model/CollaborationEntities';
import { Dimens, FontSize, Motion, Radius } from '../../components/DesignTokens';
import { AppTopBar, AppTopBarAction } from '../../components/AppTopBar';
import { TAB_BAR_CONTENT_INSET } from '../../components/NavigationMetrics';
import { EmptyView, ErrorView } from '../../components/StatusViews';
import { GlassCard } from '../../components/GlassCard';
import { monthName } from '../../model/ActivityDisplay';

@ComponentV2
export struct TodoPage {
  @Param store: TodoStore = new EmptyTodoStore();
  @Param session: SessionStore = new EmptySessionStore();
  @Param onOpenItem: (workItem: WorkItem) => void = () => {};

  @Local category: TodoCategory = TodoCategory.Pending;
  @Local metrics: DisplayMetrics = DisplayMetrics.instance();
  @Local appeared: boolean = false;
  @Local barScrolled: boolean = false;

  private topBarActions(): AppTopBarAction[] {
    const refresh: AppTopBarAction = new AppTopBarAction(
      $r('sys.symbol.arrow_clockwise'), 'refresh');
    const actions: AppTopBarAction[] = [refresh];
    return actions;
  }

  private handleBarAction(index: number): void {
    if (index === 0) {
      this.refresh();
    }
  }

  private handleSegmentSelect(index: number): void {
    this.category = index === 0 ? TodoCategory.Pending : TodoCategory.Created;
  }

  private segmentLabels(): ResourceStr[] {
    const labels: ResourceStr[] = [
      this.categoryLabel(TodoCategory.Pending),
      this.categoryLabel(TodoCategory.Created)
    ];
    return labels;
  }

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

  private initialize(): void {
    const user = this.session.user;
    this.store.initialize(user === undefined ? '' : user.accountId);
    if (user !== undefined) {
      this.store.loadAll();
    }
  }

  private async refresh(): Promise<void> {
    await this.store.refresh();
  }

  private async loadMoreAtEnd(): Promise<void> {
    for (const scope of scopesForCategory(this.category)) {
      await this.store.loadMore(scope);
    }
  }

  private categoryLabel(category: TodoCategory): ResourceStr {
    return category === TodoCategory.Pending
      ? $r('app.string.todo_segment_pending') : $r('app.string.todo_segment_created');
  }

  private scopeLabel(scope: TodoScope): ResourceStr {
    switch (scope) {
      case TodoScope.AssignedIssues:
        return $r('app.string.todo_scope_assigned_issues');
      case TodoScope.AssignedPullRequests:
        return $r('app.string.todo_scope_assigned_pull_requests');
      case TodoScope.NeedsApprovalPullRequests:
        return $r('app.string.todo_scope_needs_approval_pull_requests');
      case TodoScope.NeedsReviewPullRequests:
        return $r('app.string.todo_scope_needs_review_pull_requests');
      case TodoScope.CreatedIssues:
        return $r('app.string.todo_scope_created_issues');
      default:
        return $r('app.string.todo_scope_created_pull_requests');
    }
  }

  private emptyText(scope: TodoScope): ResourceStr {
    switch (scope) {
      case TodoScope.AssignedIssues:
        return $r('app.string.todo_empty_assigned_issues');
      case TodoScope.AssignedPullRequests:
        return $r('app.string.todo_empty_assigned_pull_requests');
      case TodoScope.NeedsApprovalPullRequests:
        return $r('app.string.todo_empty_needs_approval_pull_requests');
      case TodoScope.NeedsReviewPullRequests:
        return $r('app.string.todo_empty_needs_review_pull_requests');
      case TodoScope.CreatedIssues:
        return $r('app.string.todo_empty_created_issues');
      default:
        return $r('app.string.todo_empty_created_pull_requests');
    }
  }

  private scopeCountText(scope: TodoScope): ResourceStr {
    const state = this.store.stateFor(scope);
    if (state.loading && state.items.length === 0) {
      return $r('app.string.todo_count_loading');
    }
    if (state.errorMessage.length > 0 && state.items.length === 0) {
      return $r('app.string.todo_count_unavailable');
    }
    return $r('app.string.todo_count_loaded', state.items.length);
  }

  private scopeSymbol(scope: TodoScope): Resource {
    if (scope === TodoScope.AssignedIssues || scope === TodoScope.CreatedIssues) {
      return $r('sys.symbol.doc_text');
    }
    return $r('sys.symbol.checkmark_square');
  }

  private itemType(item: WorkItem): ResourceStr {
    return item.kind === RepositoryItemKind.Issue
      ? $r('app.string.kind_issue') : $r('app.string.kind_pull_request');
  }

  private itemSymbol(item: WorkItem): Resource {
    return item.kind === RepositoryItemKind.Issue
      ? $r('sys.symbol.doc_text') : $r('sys.symbol.checkmark_square');
  }

  private updatedText(value: string): ResourceStr {
    if (value.length === 0) {
      return $r('app.string.todo_update_time_unavailable');
    }
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) {
      return $r('app.string.todo_update_time_unavailable');
    }
    const month: string = this.string(monthName(date.getMonth()));
    return $r('app.string.todo_updated_at', month, date.getDate(), date.getFullYear(),
      this.pad(date.getHours()), this.pad(date.getMinutes()));
  }

  private string(resource: Resource): string {
    const context: common.UIAbilityContext | undefined =
      this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context === undefined) {
      return '';
    }
    try {
      return context.resourceManager.getStringSync(resource.id);
    } catch (error) {
      return '';
    }
  }

  private pad(value: number): string {
    return value < 10 ? '0' + value.toString() : value.toString();
  }

  @Builder
  retryButton(scope: TodoScope): void {
    Button($r('app.string.common_retry'))
      .fontSize(FontSize.caption)
      .height(32)
      .backgroundColor($r('app.color.ag_accent_soft'))
      .fontColor($r('app.color.ag_accent'))
      .onClick(() => {
        this.store.retry(scope);
      })
      .id('todo_retry_' + scope)
  }

  @Builder
  itemRow(item: WorkItem): void {
    Row({ space: Dimens.md }) {
      Column() {
        SymbolGlyph(this.itemSymbol(item))
          .fontSize(19)
          .fontColor([$r('app.color.ag_accent')])
      }
      .width(36)
      .height(36)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Radius.chip)
      .backgroundColor($r('app.color.ag_accent_soft'))

      Column({ space: 5 }) {
        Text(item.title)
          .fontSize(FontSize.bodyLarge)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ag_text_primary'))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(item.ref.owner + '/' + item.ref.repo)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.ag_text_secondary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Row({ space: Dimens.sm }) {
          Text(this.itemType(item))
            .fontSize(10)
            .fontColor($r('app.color.ag_accent'))
          Text('#' + item.ref.number.toString())
            .fontSize(10)
            .fontColor($r('app.color.ag_text_tertiary'))
          Text(item.state)
            .fontSize(10)
            .fontColor($r('app.color.ag_text_secondary'))
          Text(this.updatedText(item.updatedAt))
            .fontSize(10)
            .fontColor($r('app.color.ag_text_tertiary'))
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({ top: Dimens.md, bottom: Dimens.md })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .onClick(() => {
      this.onOpenItem(item);
    })
  }

  @Builder
  scopeSection(scope: TodoScope): void {
    GlassCard({
      radius: Radius.card,
      elevated: false,
      cardPadding: { left: Dimens.md, right: Dimens.md, top: Dimens.md, bottom: Dimens.md }
    }) {
      Column({ space: Dimens.xs }) {
        Row({ space: Dimens.sm }) {
          SymbolGlyph(this.scopeSymbol(scope))
            .fontSize(17)
            .fontColor([$r('app.color.ag_text_secondary')])
          Text(this.scopeLabel(scope))
            .fontSize(FontSize.bodyLarge)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ag_text_primary'))
            .layoutWeight(1)
          Text(this.scopeCountText(scope))
            .fontSize(10)
            .fontColor($r('app.color.ag_text_tertiary'))
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.store.stateFor(scope).loading && this.store.stateFor(scope).items.length === 0) {
          Row({ space: Dimens.sm }) {
            LoadingProgress()
              .width(20)
              .height(20)
              .color($r('app.color.ag_accent'))
            Text($r('app.string.todo_scope_loading'))
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_text_secondary'))
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ top: Dimens.xl, bottom: Dimens.xl })
        } else if (this.store.stateFor(scope).errorMessage.length > 0
          && this.store.stateFor(scope).items.length === 0) {
          Column({ space: Dimens.sm }) {
            ErrorView({
              message: this.store.stateFor(scope).errorMessage,
              viewId: 'todo_error_' + scope
            })
            this.retryButton(scope)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        } else if (this.store.stateFor(scope).items.length === 0) {
          EmptyView({
            text: this.emptyText(scope),
            symbol: this.scopeSymbol(scope),
            viewId: 'todo_empty_' + scope
          })
        } else {
          if (this.store.stateFor(scope).errorMessage.length > 0) {
            Row({ space: Dimens.sm }) {
              ErrorView({
                message: this.store.stateFor(scope).errorMessage,
                viewId: 'todo_partial_error_' + scope
              })
              .layoutWeight(1)
              this.retryButton(scope)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }

          ForEach(this.store.stateFor(scope).items, (item: WorkItem) => {
            Column() {
              Divider()
                .color($r('app.color.ag_separator'))
              this.itemRow(item)
            }
            .width('100%')
          }, (item: WorkItem) => item.kind + '|' + item.ref.key())

          if (this.store.stateFor(scope).loadingMore) {
            Row({ space: Dimens.sm }) {
              LoadingProgress()
                .width(18)
                .height(18)
                .color($r('app.color.ag_accent'))
              Text($r('app.string.common_loading_more'))
                .fontSize(FontSize.caption)
                .fontColor($r('app.color.ag_text_tertiary'))
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: Dimens.sm, bottom: Dimens.sm })
          } else if (this.store.stateFor(scope).hasMore) {
            Button($r('app.string.common_load_more'))
              .fontSize(FontSize.caption)
              .height(32)
              .backgroundColor($r('app.color.ag_accent_soft'))
              .fontColor($r('app.color.ag_accent'))
              .onClick(() => {
                this.store.loadMore(scope);
              })
              .id('todo_load_more_' + scope)
          } else {
            Text($r('app.string.todo_end_of_items'))
              .fontSize(10)
              .fontColor($r('app.color.ag_text_tertiary'))
              .padding({ top: Dimens.xs, bottom: Dimens.xs })
          }
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  partialFailureNotice(): void {
    if (this.store.failedScopeCount(this.category) > 0) {
      Row({ space: Dimens.sm }) {
        SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
          .fontSize(16)
          .fontColor([$r('app.color.ag_warning')])
        Text(this.store.failedScopeCount(this.category) === 1
          ? $r('app.string.todo_failed_source', this.store.failedScopeCount(this.category))
          : $r('app.string.todo_failed_sources', this.store.failedScopeCount(this.category)))
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.ag_text_secondary'))
          .layoutWeight(1)
      }
      .width('100%')
      .padding(Dimens.md)
      .borderRadius(Radius.chip)
      .backgroundColor($r('app.color.ag_surface'))
      .border({ width: 1, color: $r('app.color.ag_warning') })
    }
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
          this.partialFailureNotice()
        }

        ForEach(scopesForCategory(this.category), (scope: TodoScope) => {
          ListItem() {
            this.scopeSection(scope)
          }
        }, (scope: TodoScope) => scope)

        ListItem() {
          Text($r('app.string.todo_counts_note'))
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
      .onReachEnd(() => {
        this.loadMoreAtEnd();
      })
      .onScrollIndex((_start: number, _end: number, offset: number) => {
        const next: boolean = offset > 8;
        if (next !== this.barScrolled) {
          this.barScrolled = next;
        }
      })
      .id('todo_list')

      AppTopBar({
        title: $r('app.string.todo_title'),
        subtitle: this.session.user === undefined ? '' : '@' + this.session.user.login,
        actions: this.topBarActions(),
        segments: this.segmentLabels(),
        segmentIndex: this.category === TodoCategory.Pending ? 0 : 1,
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
    .id('todo_page')
  }
}
