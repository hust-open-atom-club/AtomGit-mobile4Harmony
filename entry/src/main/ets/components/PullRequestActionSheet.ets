import { Dimens, FontSize, Radius } from './DesignTokens';

export enum PullRequestActionSheetKind {
  Approve = 'approve',
  Merge = 'merge',
  Close = 'close'
}

/** Bottom confirmation panel; the host keeps it mounted while the write is in flight. */
@ComponentV2
export struct PullRequestActionSheet {
  @Param kind: PullRequestActionSheetKind = PullRequestActionSheetKind.Approve;
  @Param prNumber: number = 0;
  @Param headSha: string = '';
  @Param headRef: string = '';
  @Param baseRef: string = '';
  @Param mergeMethod: string = '';
  @Param busy: boolean = false;
  @Param errorMessage: string = '';
  @Param onConfirm: () => void = (): void => {};
  @Param onCancel: () => void = (): void => {};

  private shortSha(): string {
    return this.headSha.trim().length <= 12
      ? (this.headSha.trim().length === 0 ? '未知' : this.headSha.trim())
      : this.headSha.trim().substring(0, 12);
  }

  private branchLine(): string {
    const head = this.headRef.trim().length > 0 ? this.headRef.trim() : '源分支';
    const base = this.baseRef.trim().length > 0 ? this.baseRef.trim() : '目标分支';
    return head + ' → ' + base;
  }

  private title(): string {
    if (this.kind === PullRequestActionSheetKind.Approve) {
      return 'Approve 当前 head？';
    }
    if (this.kind === PullRequestActionSheetKind.Close) {
      return this.prNumber > 0
        ? '关闭 Pull Request #' + this.prNumber.toString() + '？'
        : '关闭这个 Pull Request？';
    }
    if (this.headRef.trim().length > 0 || this.baseRef.trim().length > 0) {
      return 'Merge ' + this.branchLine() + '？';
    }
    return 'Merge 这个 Pull Request？';
  }

  private confirmLabel(): string {
    if (this.kind === PullRequestActionSheetKind.Approve) {
      return 'Approve';
    }
    return this.kind === PullRequestActionSheetKind.Close ? '关闭' : 'Merge';
  }

  private confirmColor(): ResourceColor {
    return this.kind === PullRequestActionSheetKind.Close
      ? $r('app.color.ag_error') : $r('app.color.ag_accent');
  }

  private methodLabel(): string {
    const method = this.mergeMethod.trim().toLowerCase();
    if (method === 'merge') {
      return 'Merge 提交';
    }
    if (method === 'squash') {
      return '压缩提交';
    }
    if (method === 'rebase') {
      return '变基';
    }
    if (method === 'rebase_merge') {
      return '变基后 Merge';
    }
    if (method === 'ff') {
      return '快进';
    }
    return '仓库默认';
  }

  @Builder
  metaRow(label: string, value: string): void {
    Row({ space: Dimens.sm }) {
      Text(label)
        .fontSize(10)
        .fontColor($r('app.color.ag_text_tertiary'))
        .width(64)
      Text(value)
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.ag_text_primary'))
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
  }

  build() {
    Column({ space: Dimens.md }) {
      Text(this.title())
        .fontSize(FontSize.title)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.ag_text_primary'))
        .width('100%')
        .id('pr_action_sheet_title')

      Text(this.branchLine())
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.ag_text_secondary'))
        .width('100%')

      Column({ space: Dimens.sm }) {
        this.metaRow('提交', this.shortSha())
        if (this.kind === PullRequestActionSheetKind.Merge) {
          this.metaRow('方式', this.methodLabel())
        }
      }
      .width('100%')
      .padding(Dimens.md)
      .borderRadius(Radius.chip)
      .backgroundColor($r('app.color.ag_surface_sunken'))

      if (this.errorMessage.trim().length > 0) {
        Text(this.errorMessage)
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.ag_error'))
          .width('100%')
          .id('pr_action_sheet_error')
      }

      Row({ space: Dimens.sm }) {
        Button('取消')
          .layoutWeight(1)
          .height(46)
          .borderRadius(Radius.chip + 2)
          .backgroundColor($r('app.color.ag_surface_sunken'))
          .fontColor($r('app.color.ag_text_primary'))
          .enabled(!this.busy)
          .onClick(() => {
            this.onCancel();
          })
          .id('pr_action_sheet_cancel')

        Button() {
          Row({ space: Dimens.sm }) {
            if (this.busy) {
              LoadingProgress()
                .width(18)
                .height(18)
                .color($r('app.color.ag_text_on_accent'))
            }
            Text(this.busy ? '提交中' : this.confirmLabel())
              .fontSize(FontSize.body)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.ag_text_on_accent'))
          }
          .justifyContent(FlexAlign.Center)
        }
        .layoutWeight(1)
        .height(46)
        .borderRadius(Radius.chip + 2)
        .backgroundColor(this.confirmColor())
        .enabled(!this.busy)
        .onClick(() => {
          this.onConfirm();
        })
        .id('pr_action_sheet_confirm')
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: Dimens.lg, right: Dimens.lg, top: Dimens.lg, bottom: Dimens.xl })
    .backgroundColor($r('app.color.ag_surface'))
    .borderRadius({ topLeft: Radius.card + 8, topRight: Radius.card + 8 })
    .id('pr_action_sheet')
  }
}
