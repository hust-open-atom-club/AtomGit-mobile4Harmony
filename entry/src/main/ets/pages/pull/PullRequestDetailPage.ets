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
import { GlassCard } from '../../components/GlassCard';
import {
  PullRequestActionSheet,
  PullRequestActionSheetKind
} from '../../components/PullRequestActionSheet';
import { PullRequestCollaborationSheet } from '../../components/PullRequestCollaborationSheet';
import { EmptyView, ErrorView, LoadingView } from '../../components/StatusViews';
import {
  ApprovalReviewer,
  CollaborationComment,
  PullRequestApprover,
  PullRequestCommit,
  PullRequestDetail,
  PullRequestFile,
  RepositoryItemRef
} from '../../model/CollaborationEntities';
import {
  ApproverAcceptance,
  isPullRequestMerged
} from '../../model/PullRequestAction';
import { reviewDecision, ReviewDecision } from '../../model/ReviewDecision';
import { PullRequestDetailEntry } from '../../navigation/AppRoute';
import {
  ApprovalUiState,
  EmptyPullRequestDetailStore,
  MergeUiState,
  PullRequestDetailStore
} from '../../viewmodel/PullRequestDetailStore';

@ComponentV2
export struct PullRequestDetailPage {
  @Param ref: RepositoryItemRef = new RepositoryItemRef('', '', 0);
  @Param store: PullRequestDetailStore = new EmptyPullRequestDetailStore();
  @Param initialEntry: PullRequestDetailEntry = PullRequestDetailEntry.Overview;
  @Param onBack: () => void = () => {};
  @Param onOpenWeb: (url: string) => void = () => {};

  @Local selectedTab: number = 0;
  @Local selectedFileIndex: number = 0;
  @Local showSheet: boolean = false;
  @Local sheetKind: PullRequestActionSheetKind = PullRequestActionSheetKind.Approve;
  @Local sheetHeadSha: string = '';
  @Local sheetHeadRef: string = '';
  @Local sheetBaseRef: string = '';
  @Local sheetMergeMethod: string = '';
  @Local showCollaboration: boolean = false;
  @Local metrics: DisplayMetrics = DisplayMetrics.instance();

  private readonly contentScroller: Scroller = new Scroller();

  private pageTitle(): string {
    return 'Pull Request #' + this.ref.number.toString();
  }

  private webOpenEnabled(): boolean {
    return this.store.detail !== undefined && this.store.detail.htmlUrl.length > 0;
  }

  private webMenu(): HdsNavigationMenuContentOptions | undefined {
    if (!this.webOpenEnabled()) {
      return undefined;
    }
    const item: HdsNavigationMenuItemOptions = {
      content: {
        icon: $r('sys.symbol.arrow_up_right'),
        label: '在网页打开',
        action: (): void => {
          if (this.store.detail !== undefined && this.store.detail.htmlUrl.length > 0) {
            this.onOpenWeb(this.store.detail.htmlUrl);
          }
        }
      }
    };
    const items: HdsNavigationMenuItemOptions[] = [item];
    return { value: items, maxCount: 3 };
  }

  aboutToAppear(): void {
    if (this.initialEntry === PullRequestDetailEntry.Files) {
      this.selectedTab = 1;
    } else if (this.initialEntry === PullRequestDetailEntry.Comments) {
      this.selectedTab = 3;
    }
    this.store.open(this.ref).then(() => {
      this.clampFileSelection();
    });
  }

  aboutToDisappear(): void {
    this.store.cancelPending();
  }

  private clampFileSelection(): void {
    if (this.store.files.length === 0) {
      this.selectedFileIndex = 0;
    } else if (this.selectedFileIndex >= this.store.files.length) {
      this.selectedFileIndex = this.store.files.length - 1;
    }
  }

  private selectedFile(): PullRequestFile | undefined {
    if (this.store.files.length === 0) {
      return undefined;
    }
    const index = Math.max(0, Math.min(this.selectedFileIndex, this.store.files.length - 1));
    return this.store.files[index];
  }

  private shortSha(value: string): string {
    if (value.length <= 12) {
      return value.length === 0 ? '未知' : value;
    }
    return value.substring(0, 12);
  }

  private mainStateLabel(detail: PullRequestDetail): string {
    if (detail.draft && detail.state.trim().toLowerCase() === 'open') {
      return '草稿';
    }
    if (isPullRequestMerged(detail)) {
      return '已合并';
    }
    const state = detail.state.trim().toLowerCase();
    if (state === 'open') {
      return '开启中';
    }
    if (state === 'closed') {
      return '已关闭';
    }
    return state.length === 0 ? '未知' : state.toUpperCase();
  }

  private mainStateColor(detail: PullRequestDetail): ResourceColor {
    if (isPullRequestMerged(detail)) {
      return $r('app.color.ag_success');
    }
    if (detail.draft) {
      return $r('app.color.ag_warning');
    }
    if (detail.state.trim().toLowerCase() === 'open') {
      return $r('app.color.ag_success');
    }
    return $r('app.color.ag_text_secondary');
  }

  private approvalRoleColor(): ResourceColor {
    switch (this.store.approverRole()) {
      case ApproverAcceptance.Accepted:
        return $r('app.color.ag_success');
      case ApproverAcceptance.Rejected:
        return $r('app.color.ag_error');
      case ApproverAcceptance.Pending:
        return $r('app.color.ag_warning');
      case ApproverAcceptance.Author:
      case ApproverAcceptance.NotApprover:
        return $r('app.color.ag_text_secondary');
      default:
        return $r('app.color.ag_text_tertiary');
    }
  }

  private mergeRoleColor(detail: PullRequestDetail): ResourceColor {
    const label = this.store.mergeStatusLabel();
    if (label === '已合并' || label === '可 Merge') {
      return $r('app.color.ag_success');
    }
    if (label === '已关闭') {
      return $r('app.color.ag_text_secondary');
    }
    if (label === '无 Merge 权限' || label === '未知') {
      return $r('app.color.ag_warning');
    }
    if (label === '不可 Merge' || label === '存在冲突') {
      return $r('app.color.ag_error');
    }
    return $r('app.color.ag_text_secondary');
  }

  private closeRoleColor(): ResourceColor {
    const label = this.store.closeStatusLabel();
    if (label === '可关闭') {
      return $r('app.color.ag_success');
    }
    if (label === '无权限') {
      return $r('app.color.ag_error');
    }
    if (label === '未知') {
      return $r('app.color.ag_warning');
    }
    return $r('app.color.ag_text_secondary');
  }

  private isClosedState(): boolean {
    const detail = this.currentDetail();
    return !isPullRequestMerged(detail) && detail.state.trim().toLowerCase() === 'closed';
  }

  private branchLine(detail: PullRequestDetail): string {
    const head = detail.headRef.trim().length > 0 ? detail.headRef.trim() : '源分支';
    const base = detail.baseRef.trim().length > 0 ? detail.baseRef.trim() : '目标分支';
    return head + ' → ' + base;
  }

  private reviewerLabel(reviewer: ApprovalReviewer): string {
    switch (reviewDecision(reviewer.acceptStatus)) {
      case ReviewDecision.Approved:
        return 'Review 已通过';
      case ReviewDecision.Rejected:
        return 'Review 未通过';
      case ReviewDecision.Pending:
        return '待 Review';
      default:
        return '未知';
    }
  }

  private reviewerColor(reviewer: ApprovalReviewer): ResourceColor {
    switch (reviewDecision(reviewer.acceptStatus)) {
      case ReviewDecision.Approved:
        return $r('app.color.ag_success');
      case ReviewDecision.Rejected:
        return $r('app.color.ag_error');
      case ReviewDecision.Pending:
        return $r('app.color.ag_warning');
      default:
        return $r('app.color.ag_text_tertiary');
    }
  }

  private approverLabel(approver: PullRequestApprover): string {
    switch (reviewDecision(approver.acceptStatus)) {
      case ReviewDecision.Approved:
        return '已接受 Approve';
      case ReviewDecision.Rejected:
        return '已拒绝 Approve';
      case ReviewDecision.Pending:
        return '待 Approve';
      default:
        return '未知';
    }
  }

  private approverColor(approver: PullRequestApprover): ResourceColor {
    switch (reviewDecision(approver.acceptStatus)) {
      case ReviewDecision.Approved:
        return $r('app.color.ag_success');
      case ReviewDecision.Rejected:
        return $r('app.color.ag_error');
      case ReviewDecision.Pending:
        return $r('app.color.ag_warning');
      default:
        return $r('app.color.ag_text_tertiary');
    }
  }

  private isCurrentUser(login: string): boolean {
    const viewer = this.store.currentLogin().trim().toLowerCase();
    return viewer.length > 0 && viewer === login.trim().toLowerCase();
  }

  private fileStatus(file: PullRequestFile): string {
    if (file.tooLarge || file.status === 'too_large') {
      return '过大';
    }
    if (file.status === 'binary') {
      return '二进制';
    }
    if (file.status === 'added') {
      return '新增';
    }
    if (file.status === 'deleted') {
      return '删除';
    }
    if (file.status === 'renamed') {
      return '重命名';
    }
    return '修改';
  }

  private fileStatusColor(file: PullRequestFile): ResourceColor {
    if (file.status === 'added') {
      return $r('app.color.ag_success');
    }
    if (file.status === 'deleted' || file.tooLarge || file.status === 'too_large') {
      return $r('app.color.ag_error');
    }
    if (file.status === 'renamed' || file.status === 'binary') {
      return $r('app.color.ag_warning');
    }
    return $r('app.color.ag_accent');
  }

  private patchFallback(file: PullRequestFile): string {
    if (file.tooLarge || file.status === 'too_large') {
      return '该文件被 AtomGit 标记为过大，无法显示补丁，请在网页打开 Pull Request 查看。';
    }
    if (file.status === 'binary') {
      return '二进制文件，无法显示文本差异。';
    }
    return '该文件暂无可用补丁，请在网页打开 Pull Request 查看变更。';
  }

  private commentMeta(comment: CollaborationComment): string {
    const parts: string[] = [];
    if (comment.commentType.length > 0) {
      parts.push(comment.commentType === 'diff_comment' ? 'Review 评论' : '评论');
    }
    if (comment.createdAt.length > 0) {
      parts.push(comment.createdAt);
    }
    if (comment.resolved) {
      parts.push('已解决');
    }
    return parts.join(' · ');
  }

  private commitSha(sha: string): string {
    const value = sha.trim();
    if (value.length === 0) {
      return '未知';
    }
    return value.length <= 8 ? value : value.substring(0, 8);
  }

  private commitTitle(message: string): string {
    const first = message.split('\n')[0].trim();
    return first.length === 0 ? '（无提交信息）' : first;
  }

  private commitAuthor(commit: PullRequestCommit): string {
    if (commit.authorLogin.length > 0) {
      return '@' + commit.authorLogin;
    }
    return commit.authorName.length > 0 ? commit.authorName : '未知作者';
  }

  private tabLabel(index: number): string {
    if (index === 0) {
      return '概览';
    }
    if (index === 1) {
      return this.store.files.length > 0
        ? '文件 ' + this.store.files.length.toString() : '文件';
    }
    if (index === 2) {
      return this.store.commits.length > 0
        ? '提交 ' + this.store.commits.length.toString() : '提交';
    }
    const detail = this.store.detail;
    return detail !== undefined && detail.commentCount > 0
      ? '评论 ' + detail.commentCount.toString() : '评论';
  }

  private selectTab(index: number): void {
    if (this.selectedTab === index) {
      return;
    }
    this.selectedTab = index;
    this.contentScroller.scrollEdge(Edge.Top);
  }

  private baseLabel(detail: PullRequestDetail): string {
    return detail.baseRef.trim().length > 0 ? detail.baseRef.trim() : '目标分支';
  }

  private unknownActionMessage(): string {
    if (this.store.approvalState === ApprovalUiState.Unconfirmed
      || this.store.approvalState === ApprovalUiState.Unknown) {
      return this.store.approvalErrorMessage.length > 0
        ? this.store.approvalErrorMessage : 'Approve 结果未确认，请检查状态。';
    }
    if (this.store.mergeState === MergeUiState.Unconfirmed
      || this.store.mergeState === MergeUiState.Unknown) {
      return this.store.mergeErrorMessage.length > 0
        ? this.store.mergeErrorMessage : 'Merge 结果未确认，请检查状态。';
    }
    return this.store.closeErrorMessage.length > 0
      ? this.store.closeErrorMessage : '关闭结果未确认，请检查状态。';
  }

  private busyActionLabel(): string {
    if (this.store.approving) {
      return '正在为当前提交接受 Approve';
    }
    if (this.store.merging) {
      return '正在 Merge 当前提交';
    }
    return '正在关闭 Pull Request';
  }

  private openApproveSheet(): void {
    const detail = this.store.detail;
    if (detail === undefined || !this.store.canApprove()) {
      return;
    }
    this.sheetKind = PullRequestActionSheetKind.Approve;
    this.sheetHeadSha = detail.headSha;
    this.sheetHeadRef = detail.headRef;
    this.sheetBaseRef = detail.baseRef;
    this.sheetMergeMethod = detail.mergeMethod;
    this.showSheet = true;
  }

  private openMergeSheet(): void {
    const detail = this.store.detail;
    if (detail === undefined || !this.store.canMerge()) {
      return;
    }
    this.sheetKind = PullRequestActionSheetKind.Merge;
    this.sheetHeadSha = detail.headSha;
    this.sheetHeadRef = detail.headRef;
    this.sheetBaseRef = detail.baseRef;
    this.sheetMergeMethod = detail.mergeMethod;
    this.showSheet = true;
  }

  private openCloseSheet(): void {
    const detail = this.store.detail;
    if (detail === undefined || !this.store.canClose()) {
      return;
    }
    this.sheetKind = PullRequestActionSheetKind.Close;
    this.sheetHeadSha = detail.headSha;
    this.sheetHeadRef = detail.headRef;
    this.sheetBaseRef = detail.baseRef;
    this.sheetMergeMethod = detail.mergeMethod;
    this.showSheet = true;
  }

  private closeSheet(): void {
    if (this.store.approving || this.store.merging || this.store.closing) {
      return;
    }
    this.showSheet = false;
  }

  private confirmSheet(): void {
    if (this.store.approving || this.store.merging || this.store.closing) {
      return;
    }
    const kind = this.sheetKind;
    const head = this.sheetHeadSha;
    const method = this.sheetMergeMethod;
    const base = this.sheetBaseRef;
    const task = kind === PullRequestActionSheetKind.Approve
      ? this.store.approve(head)
      : kind === PullRequestActionSheetKind.Merge
        ? this.store.merge(head, method, base) : this.store.close();
    task.then((confirmed: boolean) => {
      if (confirmed || this.store.canCheckStatus()) {
        this.showSheet = false;
      }
    });
  }

  private currentDetail(): PullRequestDetail {
    return this.store.detailView();
  }

  @Builder
  headerCard(): void {
    GlassCard({ cardPadding: { left: Dimens.lg, right: Dimens.lg, top: Dimens.md, bottom: Dimens.md } }) {
      Column({ space: Dimens.sm }) {
        Row({ space: Dimens.sm }) {
          Text(this.mainStateLabel(this.currentDetail()))
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.mainStateColor(this.currentDetail()))
            .padding({ left: Dimens.sm, right: Dimens.sm, top: 4, bottom: 4 })
            .borderRadius(Radius.chip)
            .backgroundColor($r('app.color.ag_surface_sunken'))
            .id('pr_state_chip')
          Blank()
        }
        .width('100%')

        Text(this.currentDetail().title.length === 0 ? '无标题 Pull Request' : this.currentDetail().title)
          .fontSize(FontSize.headline)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ag_text_primary'))
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text('@' + (this.currentDetail().author.length === 0 ? '未知' : this.currentDetail().author)
          + ' · ' + this.branchLine(this.currentDetail()) + ' · ' + this.shortSha(this.currentDetail().headSha))
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.ag_text_secondary'))
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Row({ space: Dimens.md }) {
          Column({ space: 2 }) {
            Text('你的 Approve')
              .fontSize(9)
              .fontColor($r('app.color.ag_text_tertiary'))
            Text(this.store.approverStatusLabel())
              .fontSize(FontSize.caption)
              .fontColor(this.approvalRoleColor())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .id('pr_approval_role')
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 2 }) {
            Text('MERGE')
              .fontSize(9)
              .fontColor($r('app.color.ag_text_tertiary'))
            Text(this.store.mergeStatusLabel())
              .fontSize(FontSize.caption)
              .fontColor(this.mergeRoleColor(this.currentDetail()))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .id('pr_merge_role')
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 2 }) {
            Text('关闭')
              .fontSize(9)
              .fontColor($r('app.color.ag_text_tertiary'))
            Text(this.store.closeStatusLabel())
              .fontSize(FontSize.caption)
              .fontColor(this.closeRoleColor())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .id('pr_close_role')
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
      }
      .width('100%')
    }
  }

  @Builder
  tabChip(index: number): void {
    Text(this.tabLabel(index))
      .fontSize(FontSize.caption)
      .fontWeight(this.selectedTab === index ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.selectedTab === index
        ? $r('app.color.ag_accent') : $r('app.color.ag_text_secondary'))
      .textAlign(TextAlign.Center)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .height(34)
      .layoutWeight(1)
      .borderRadius(Radius.chip)
      .backgroundColor(this.selectedTab === index
        ? $r('app.color.ag_accent_soft') : $r('app.color.ag_surface_sunken'))
      .onClick(() => {
        this.selectTab(index);
      })
      .id('pr_tab_' + index.toString())
  }

  @Builder
  tabsBar(): void {
    Row({ space: Dimens.sm }) {
      this.tabChip(0)
      this.tabChip(1)
      this.tabChip(2)
      this.tabChip(3)
    }
    .width('100%')
    .padding({ left: Dimens.lg, right: Dimens.lg, top: Dimens.sm, bottom: Dimens.sm })
  }

  @Builder
  descriptionCard(): void {
    GlassCard() {
      Column({ space: Dimens.md }) {
        Text('描述')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ag_text_tertiary'))
          .width('100%')
        Text(this.currentDetail().body.length === 0 ? '暂无描述。' : this.currentDetail().body)
          .fontSize(FontSize.bodyLarge)
          .lineHeight(22)
          .fontColor($r('app.color.ag_text_primary'))
          .width('100%')

        Divider().color($r('app.color.ag_separator'))

        Row({ space: Dimens.md }) {
          Column({ space: 2 }) {
            Text('源分支')
              .fontSize(9)
              .fontColor($r('app.color.ag_text_tertiary'))
            Text((this.currentDetail().headRef.length > 0 ? this.currentDetail().headRef : '源分支') + ' · '
              + this.shortSha(this.currentDetail().headSha))
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_text_primary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 2 }) {
            Text('目标分支')
              .fontSize(9)
              .fontColor($r('app.color.ag_text_tertiary'))
            Text((this.currentDetail().baseRef.length > 0 ? this.currentDetail().baseRef : '目标分支') + ' · '
              + this.shortSha(this.currentDetail().baseSha))
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_text_primary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding(Dimens.md)
        .borderRadius(Radius.chip)
        .backgroundColor($r('app.color.ag_surface_sunken'))

        if (this.currentDetail().mergedAt.length > 0) {
          Text('已于 ' + this.currentDetail().mergedAt + ' 合并')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.ag_success'))
            .width('100%')
        }
      }
      .width('100%')
    }
  }

  @Builder
  participantsCard(): void {
    GlassCard() {
      Column({ space: Dimens.md }) {
        Row({ space: Dimens.sm }) {
          Text('参与者')
            .fontSize(FontSize.title)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ag_text_primary'))
            .layoutWeight(1)
          if (this.store.canManageCollaboration()) {
            Button('管理')
              .height(32)
              .fontSize(FontSize.caption)
              .backgroundColor($r('app.color.ag_accent_soft'))
              .fontColor($r('app.color.ag_accent'))
              .onClick(() => {
                this.showCollaboration = true;
              })
              .id('pr_manage_roles')
          }
        }
        .width('100%')

        Row({ space: Dimens.sm }) {
          SymbolGlyph($r('sys.symbol.person_crop_circle_fill'))
            .fontSize(18)
            .fontColor([$r('app.color.ag_accent')])
          Column({ space: 2 }) {
            Text(this.currentDetail().author.length === 0 ? '未知作者' : this.currentDetail().author)
              .fontSize(FontSize.body)
              .fontColor($r('app.color.ag_text_primary'))
            Text('@' + (this.currentDetail().author.length === 0 ? '未知' : this.currentDetail().author))
              .fontSize(10)
              .fontColor($r('app.color.ag_text_tertiary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Text('作者')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.ag_text_secondary'))
        }
        .width('100%')

        Divider().color($r('app.color.ag_separator'))

        Text('Reviewers')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ag_text_tertiary'))
          .width('100%')

        if (this.currentDetail().approvalReviewers.length === 0) {
          Text('没有被邀请的 Reviewer。')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.ag_text_tertiary'))
            .width('100%')
        } else {
          ForEach(this.currentDetail().approvalReviewers, (reviewer: ApprovalReviewer) => {
            Row({ space: Dimens.sm }) {
              SymbolGlyph($r('sys.symbol.person_crop_circle_fill'))
                .fontSize(18)
                .fontColor([this.isCurrentUser(reviewer.login)
                  ? $r('app.color.ag_accent') : $r('app.color.ag_text_tertiary')])
              Column({ space: 2 }) {
                Text(reviewer.name.length === 0 ? reviewer.login : reviewer.name)
                  .fontSize(FontSize.body)
                  .fontColor($r('app.color.ag_text_primary'))
                Text('@' + reviewer.login)
                  .fontSize(10)
                  .fontColor($r('app.color.ag_text_tertiary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              Text(this.reviewerLabel(reviewer))
                .fontSize(FontSize.caption)
                .fontColor(this.reviewerColor(reviewer))
            }
            .width('100%')
            .padding(this.isCurrentUser(reviewer.login) ? Dimens.sm : 0)
            .borderRadius(Radius.chip)
            .backgroundColor(this.isCurrentUser(reviewer.login)
              ? $r('app.color.ag_accent_soft') : Color.Transparent)
          }, (reviewer: ApprovalReviewer) => reviewer.login + '|' + reviewer.name + '|'
            + reviewer.acceptStatus)
        }

        Divider().color($r('app.color.ag_separator'))

        Text('Approver / 指派人')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ag_text_tertiary'))
          .width('100%')

        if (this.currentDetail().assignees.length === 0) {
          Text('没有被指派的 Approver。')
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.ag_text_tertiary'))
            .width('100%')
        } else {
          ForEach(this.currentDetail().assignees, (approver: PullRequestApprover) => {
            Row({ space: Dimens.sm }) {
              SymbolGlyph($r('sys.symbol.person_crop_circle_fill'))
                .fontSize(18)
                .fontColor([this.isCurrentUser(approver.login)
                  ? $r('app.color.ag_accent') : $r('app.color.ag_text_tertiary')])
              Column({ space: 2 }) {
                Text(approver.name.length === 0 ? approver.login : approver.name)
                  .fontSize(FontSize.body)
                  .fontColor($r('app.color.ag_text_primary'))
                Row({ space: Dimens.xs }) {
                  Text('@' + approver.login)
                    .fontSize(10)
                    .fontColor($r('app.color.ag_text_tertiary'))
                  if (approver.codeOwner) {
                    Text('代码所有者')
                      .fontSize(9)
                      .fontColor($r('app.color.ag_accent'))
                      .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                      .borderRadius(Radius.chip)
                      .backgroundColor($r('app.color.ag_accent_soft'))
                  }
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              Text(this.approverLabel(approver))
                .fontSize(FontSize.caption)
                .fontColor(this.approverColor(approver))
            }
            .width('100%')
            .padding(this.isCurrentUser(approver.login) ? Dimens.sm : 0)
            .borderRadius(Radius.chip)
            .backgroundColor(this.isCurrentUser(approver.login)
              ? $r('app.color.ag_accent_soft') : Color.Transparent)
          }, (approver: PullRequestApprover) => approver.login + '|' + approver.name + '|'
            + approver.acceptStatus + '|' + (approver.codeOwner ? '1' : '0'))
        }

        if (this.currentDetail().testers.length > 0) {
          Divider().color($r('app.color.ag_separator'))

          Text('测试人')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ag_text_tertiary'))
            .width('100%')

          ForEach(this.currentDetail().testers, (login: string) => {
            Row({ space: Dimens.sm }) {
              SymbolGlyph($r('sys.symbol.person_crop_circle_fill'))
                .fontSize(18)
                .fontColor([this.isCurrentUser(login)
                  ? $r('app.color.ag_accent') : $r('app.color.ag_text_tertiary')])
              Text('@' + login)
                .fontSize(FontSize.body)
                .fontColor($r('app.color.ag_text_primary'))
                .layoutWeight(1)
            }
            .width('100%')
            .padding(this.isCurrentUser(login) ? Dimens.sm : 0)
            .borderRadius(Radius.chip)
            .backgroundColor(this.isCurrentUser(login)
              ? $r('app.color.ag_accent_soft') : Color.Transparent)
          }, (login: string) => login)
        }
      }
      .width('100%')
    }
  }

  @Builder
  filesCard(): void {
    GlassCard() {
      Column({ space: Dimens.md }) {
        if (this.store.approvalNeedsReview) {
          Column({ space: Dimens.sm }) {
            Text('最新提交已变更，请先 Review 最新文件再 Approve 该版本。')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_warning'))
              .width('100%')
            Button('标记最新提交已 Review')
              .width('100%')
              .height(40)
              .borderRadius(Radius.chip + 2)
              .backgroundColor($r('app.color.ag_warning'))
              .fontColor($r('app.color.ag_text_on_accent'))
              .onClick(() => {
                this.store.markLatestHeadReviewed();
              })
              .id('pr_review_latest_head')
          }
          .width('100%')
          .padding(Dimens.md)
          .borderRadius(Radius.chip)
          .backgroundColor($r('app.color.ag_surface_sunken'))
        }

        Row() {
          Text('变更文件')
            .fontSize(FontSize.title)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ag_text_primary'))
          Blank()
          if (this.store.loadingFiles) {
            LoadingProgress()
              .width(18)
              .height(18)
              .color($r('app.color.ag_accent'))
          } else {
            Text(this.store.files.length.toString() + ' 个已加载')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_text_tertiary'))
          }
        }
        .width('100%')

        if (this.store.filesErrorMessage.length > 0) {
          ErrorView({
            message: this.store.filesErrorMessage,
            retryable: false,
            fontSize: FontSize.caption,
            padH: 0,
            padV: 0,
            viewId: 'pr_files_error'
          })
          Button('重试加载文件')
            .height(34)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.ag_accent'))
            .backgroundColor($r('app.color.ag_accent_soft'))
            .onClick(() => {
              this.store.refreshFiles();
            })
        }

        if (this.store.files.length === 0) {
          EmptyView({
            text: this.store.loadingFiles ? '正在加载变更文件' : '没有返回变更文件。',
            symbol: $r('sys.symbol.doc_text'),
            viewId: 'pr_files_empty'
          })
        } else {
          if (this.store.filesAtLimit) {
            Text('文件列表可能受客户端上限限制，请在网页打开 Pull Request 查看完整内容。')
              .fontSize(10)
              .fontColor($r('app.color.ag_warning'))
              .width('100%')
          }

          Scroll() {
            Row({ space: Dimens.sm }) {
              ForEach(this.store.files, (file: PullRequestFile, index: number) => {
                Text(file.path)
                  .fontSize(FontSize.caption)
                  .fontColor(this.selectedFileIndex === index
                    ? $r('app.color.ag_accent') : $r('app.color.ag_text_secondary'))
                  .fontWeight(this.selectedFileIndex === index
                    ? FontWeight.Medium : FontWeight.Regular)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .padding({ left: Dimens.md, right: Dimens.md, top: 7, bottom: 7 })
                  .borderRadius(Radius.chip)
                  .backgroundColor(this.selectedFileIndex === index
                    ? $r('app.color.ag_accent_soft') : $r('app.color.ag_surface_sunken'))
                  .onClick(() => {
                    this.selectedFileIndex = index;
                  })
                  .id('pr_file_' + index.toString())
              }, (file: PullRequestFile, index: number) => file.path + '#' + index.toString())
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .height(38)

          if (this.selectedFile() !== undefined) {
            Column({ space: Dimens.sm }) {
              Row({ space: Dimens.sm }) {
                Text(this.selectedFile()?.path ?? '')
                  .fontSize(FontSize.body)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.ag_text_primary'))
                  .layoutWeight(1)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.fileStatus(this.selectedFile() as PullRequestFile))
                  .fontSize(10)
                  .fontColor(this.fileStatusColor(this.selectedFile() as PullRequestFile))
              }
              .width('100%')

              if ((this.selectedFile() as PullRequestFile).oldPath.length > 0
                && (this.selectedFile() as PullRequestFile).oldPath
                  !== (this.selectedFile() as PullRequestFile).path) {
                Text((this.selectedFile() as PullRequestFile).oldPath + ' → '
                  + (this.selectedFile() as PullRequestFile).path)
                  .fontSize(10)
                  .fontColor($r('app.color.ag_text_tertiary'))
                  .width('100%')
              }
              Row({ space: Dimens.md }) {
                Text('+' + (this.selectedFile() as PullRequestFile).additions.toString())
                  .fontSize(10)
                  .fontColor($r('app.color.ag_success'))
                Text('-' + (this.selectedFile() as PullRequestFile).deletions.toString())
                  .fontSize(10)
                  .fontColor($r('app.color.ag_error'))
              }
              .width('100%')

              if ((this.selectedFile() as PullRequestFile).patch !== undefined) {
                Text((this.selectedFile() as PullRequestFile).patch)
                  .fontSize(11)
                  .lineHeight(17)
                  .fontColor($r('app.color.ag_text_primary'))
                  .width('100%')
                  .padding(Dimens.md)
                  .borderRadius(Radius.chip)
                  .backgroundColor($r('app.color.ag_surface_sunken'))
                  .textSelectable(TextSelectableMode.SELECTABLE_UNFOCUSABLE)
                  .id('pr_selected_patch')
                if ((this.selectedFile() as PullRequestFile).truncated) {
                  Text('差异内容已按客户端大小上限截断，请在网页打开 Pull Request 查看完整差异。')
                    .fontSize(10)
                    .fontColor($r('app.color.ag_warning'))
                    .width('100%')
                    .id('pr_patch_truncated')
                }
              } else {
                Text(this.patchFallback(this.selectedFile() as PullRequestFile))
                  .fontSize(FontSize.caption)
                  .fontColor($r('app.color.ag_text_secondary'))
                  .width('100%')
                  .padding(Dimens.md)
                  .borderRadius(Radius.chip)
                  .backgroundColor($r('app.color.ag_surface_sunken'))
                  .id('pr_patch_unavailable')
              }
            }
            .width('100%')
            .padding({ top: Dimens.sm })
          }
        }
      }
      .width('100%')
    }
  }

  @Builder
  commitsCard(): void {
    GlassCard() {
      Column({ space: Dimens.md }) {
        Row() {
          Text('提交')
            .fontSize(FontSize.title)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ag_text_primary'))
          Blank()
          if (this.store.loadingCommits) {
            LoadingProgress()
              .width(18)
              .height(18)
              .color($r('app.color.ag_accent'))
          } else {
            Text(this.store.commits.length.toString() + ' 个已加载')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_text_tertiary'))
          }
        }
        .width('100%')

        if (this.store.commitsErrorMessage.length > 0) {
          ErrorView({
            message: this.store.commitsErrorMessage,
            retryable: false,
            fontSize: FontSize.caption,
            padH: 0,
            padV: 0,
            viewId: 'pr_commits_error'
          })
          Button('重试加载提交')
            .height(34)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.ag_accent'))
            .backgroundColor($r('app.color.ag_accent_soft'))
            .onClick(() => {
              this.store.refreshCommits();
            })
        }

        if (this.store.commits.length === 0) {
          EmptyView({
            text: this.store.loadingCommits ? '正在加载提交' : '没有返回提交。',
            symbol: $r('sys.symbol.doc_text'),
            viewId: 'pr_commits_empty'
          })
        } else {
          if (this.store.commitsAtLimit) {
            Text('提交列表可能受客户端上限限制，请在网页打开 Pull Request 查看完整提交历史。')
              .fontSize(10)
              .fontColor($r('app.color.ag_warning'))
              .width('100%')
          }

          Column({ space: Dimens.sm }) {
            ForEach(this.store.commits, (commit: PullRequestCommit, index: number) => {
              Column({ space: 5 }) {
                Row({ space: Dimens.sm }) {
                  Text(this.commitSha(commit.sha))
                    .fontSize(10)
                    .fontColor($r('app.color.ag_accent'))
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(Radius.chip - 4)
                    .backgroundColor($r('app.color.ag_accent_soft'))
                  Blank()
                  Text(commit.committedAt)
                    .fontSize(9)
                    .fontColor($r('app.color.ag_text_tertiary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('100%')

                Text(this.commitTitle(commit.message))
                  .fontSize(FontSize.body)
                  .lineHeight(21)
                  .fontColor($r('app.color.ag_text_primary'))
                  .width('100%')
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                Row({ space: Dimens.xs }) {
                  Text(this.commitAuthor(commit))
                    .fontSize(10)
                    .fontColor($r('app.color.ag_text_secondary'))
                  Blank()
                  if (commit.htmlUrl.length > 0) {
                    SymbolGlyph($r('sys.symbol.arrow_up_right'))
                      .fontSize(12)
                      .fontColor([$r('app.color.ag_text_tertiary')])
                  }
                }
                .width('100%')
              }
              .width('100%')
              .padding(Dimens.md)
              .borderRadius(Radius.chip)
              .backgroundColor($r('app.color.ag_surface_sunken'))
              .onClick(() => {
                if (commit.htmlUrl.length > 0) {
                  this.onOpenWeb(commit.htmlUrl);
                }
              })
              .id('pr_commit_' + index.toString())
            }, (commit: PullRequestCommit, index: number) =>
              commit.sha + '#' + index.toString())
          }
          .width('100%')
        }
      }
      .width('100%')
    }
  }

  @Builder
  commentsCard(): void {
    GlassCard() {
      Column({ space: Dimens.md }) {
        Row() {
          Text('评论')
            .fontSize(FontSize.title)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.ag_text_primary'))
          Blank()
          if (this.store.loadingComments) {
            LoadingProgress()
              .width(18)
              .height(18)
              .color($r('app.color.ag_accent'))
          }
        }
        .width('100%')

        if (this.store.commentsErrorMessage.length > 0) {
          ErrorView({
            message: this.store.commentsErrorMessage,
            retryable: false,
            fontSize: FontSize.caption,
            padH: 0,
            padV: 0,
            viewId: 'pr_comments_error'
          })
          Button('重试加载评论')
            .height(34)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.ag_accent'))
            .backgroundColor($r('app.color.ag_accent_soft'))
            .onClick(() => {
              this.store.refreshComments();
            })
        }

        if (this.store.comments.length === 0) {
          EmptyView({
            text: this.store.loadingComments ? '正在加载评论' : '暂无评论。',
            viewId: 'pr_comments_empty'
          })
        } else {
          Column({ space: Dimens.sm }) {
            ForEach(this.store.comments, (comment: CollaborationComment) => {
              Column({ space: 5 }) {
                Row({ space: Dimens.sm }) {
                  Text('@' + (comment.author.length === 0 ? '未知' : comment.author))
                    .fontSize(FontSize.caption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.ag_text_primary'))
                  if (comment.parentId.length > 0) {
                    Text('回复')
                      .fontSize(9)
                      .fontColor($r('app.color.ag_accent'))
                  }
                  Blank()
                  Text(this.commentMeta(comment))
                    .fontSize(9)
                    .fontColor($r('app.color.ag_text_tertiary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('100%')

                Text(comment.body)
                  .fontSize(FontSize.body)
                  .lineHeight(21)
                  .fontColor($r('app.color.ag_text_primary'))
                  .width('100%')
              }
              .width('100%')
              .padding(Dimens.md)
              .borderRadius(Radius.chip)
              .backgroundColor($r('app.color.ag_surface_sunken'))
            }, (comment: CollaborationComment) => comment.id + '|' + comment.parentId + '|' + comment.createdAt)
          }
          .width('100%')

          if (this.store.commentsHasMore) {
            Button(this.store.loadingMoreComments ? '正在加载更多评论' : '加载更多评论')
              .height(36)
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_accent'))
              .backgroundColor($r('app.color.ag_accent_soft'))
              .enabled(!this.store.loadingMoreComments)
              .onClick(() => {
                this.store.loadMoreComments();
              })
              .id('pr_comments_load_more')
          }
        }

        Divider().color($r('app.color.ag_separator'))

        TextArea({
          text: this.store.commentDraft,
          placeholder: '写下评论。'
        })
          .height(112)
          .width('100%')
          .fontSize(FontSize.body)
          .fontColor($r('app.color.ag_text_primary'))
          .backgroundColor($r('app.color.ag_surface_sunken'))
          .borderRadius(Radius.chip)
          .border({ width: 1, color: $r('app.color.ag_card_border') })
          .enabled(!this.store.sendingComment)
          .onChange((value: string) => {
            this.store.setCommentDraft(value);
          })
          .id('pr_comment_input')

        if (this.store.commentErrorMessage.length > 0) {
          ErrorView({
            message: this.store.commentErrorMessage,
            retryable: false,
            fontSize: FontSize.caption,
            padH: 0,
            padV: 0,
            viewId: 'pr_comment_send_error'
          })
        }

        if (this.store.commentSubmissionConfirmed) {
          Text('已重新加载评论并确认发布成功。')
            .fontSize(10)
            .fontColor($r('app.color.ag_success'))
            .width('100%')
            .id('pr_comment_confirmed')
        }

        Button() {
          Row({ space: Dimens.sm }) {
            if (this.store.sendingComment) {
              LoadingProgress()
                .width(18)
                .height(18)
                .color($r('app.color.ag_text_on_accent'))
            }
            Text(this.store.sendingComment ? '正在发送并确认评论' : '发送评论')
              .fontSize(FontSize.body)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.ag_text_on_accent'))
          }
          .justifyContent(FlexAlign.Center)
        }
        .width('100%')
        .height(44)
        .borderRadius(Radius.chip + 2)
        .backgroundColor($r('app.color.ag_accent'))
        .enabled(!this.store.sendingComment && this.store.commentDraft.trim().length > 0)
        .onClick(() => {
          this.store.sendComment();
        })
        .id('pr_comment_send')
      }
      .width('100%')
    }
  }

  @Builder
  overviewTab(): void {
    Column({ space: Dimens.md }) {
      this.descriptionCard()
      this.participantsCard()
    }
    .width('100%')
  }

  @Builder
  activeTabContent(): void {
    if (this.selectedTab === 1) {
      this.filesCard()
    } else if (this.selectedTab === 2) {
      this.commitsCard()
    } else if (this.selectedTab === 3) {
      this.commentsCard()
    } else {
      this.overviewTab()
    }
  }

  @Builder
  bottomBar(): void {
    Column({ space: Dimens.sm }) {
      Divider().color($r('app.color.ag_separator'))
      if (this.store.approving || this.store.merging || this.store.closing) {
        Row({ space: Dimens.sm }) {
          LoadingProgress()
            .width(20)
            .height(20)
            .color($r('app.color.ag_accent'))
          Text(this.busyActionLabel())
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.ag_text_secondary'))
        }
        .width('100%')
      } else if (this.store.canCheckStatus()) {
        Text(this.unknownActionMessage())
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.ag_warning'))
          .width('100%')
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Button('检查状态')
          .width('100%')
          .height(46)
          .borderRadius(Radius.chip + 2)
          .backgroundColor($r('app.color.ag_surface_sunken'))
          .fontColor($r('app.color.ag_text_primary'))
          .onClick(() => {
            this.store.checkStatus();
          })
          .id('pr_bottom_check_status')
      } else if (this.store.approvalNeedsReview) {
        Button('Review 最新提交')
          .width('100%')
          .height(46)
          .borderRadius(Radius.chip + 2)
          .backgroundColor($r('app.color.ag_warning'))
          .fontColor($r('app.color.ag_text_on_accent'))
          .onClick(() => {
            this.selectTab(1);
          })
          .id('pr_bottom_review_head')
      }

      if (isPullRequestMerged(this.currentDetail())) {
        Text('该 Pull Request 已合并。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.ag_success'))
          .width('100%')
          .textAlign(TextAlign.Center)
          .id('pr_bottom_merged')
      } else if (this.isClosedState()) {
        Text('该 Pull Request 已关闭。')
          .fontSize(FontSize.caption)
          .fontColor($r('app.color.ag_text_secondary'))
          .width('100%')
          .textAlign(TextAlign.Center)
          .id('pr_bottom_closed')
      } else {
        if (!this.store.approving && !this.store.merging && !this.store.closing
          && !this.store.canCheckStatus()) {
          if (this.store.approvalErrorMessage.length > 0) {
            Text(this.store.approvalErrorMessage)
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_error'))
              .width('100%')
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .id('pr_approval_error')
          }
          if (this.store.mergeErrorMessage.length > 0) {
            Text(this.store.mergeErrorMessage)
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_error'))
              .width('100%')
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .id('pr_merge_error')
          }
          if (this.store.closeErrorMessage.length > 0) {
            Text(this.store.closeErrorMessage)
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_error'))
              .width('100%')
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .id('pr_close_error')
          }
        }

        Row({ space: Dimens.sm }) {
          Button('Approve')
            .layoutWeight(1)
            .height(46)
            .borderRadius(Radius.chip + 2)
            .backgroundColor(this.store.canApprove()
              ? (this.store.canMerge()
                ? $r('app.color.ag_surface_sunken') : $r('app.color.ag_accent'))
              : $r('app.color.ag_surface_sunken'))
            .fontColor(this.store.canApprove()
              ? (this.store.canMerge()
                ? $r('app.color.ag_accent') : $r('app.color.ag_text_on_accent'))
              : $r('app.color.ag_text_tertiary'))
            .fontSize(FontSize.body)
            .enabled(this.store.canApprove())
            .onClick(() => {
              this.openApproveSheet();
            })
            .id('pr_bottom_approve')
          Button('Merge 到 ' + this.baseLabel(this.currentDetail()))
            .layoutWeight(1)
            .height(46)
            .borderRadius(Radius.chip + 2)
            .backgroundColor(this.store.canMerge()
              ? $r('app.color.ag_accent') : $r('app.color.ag_surface_sunken'))
            .fontColor(this.store.canMerge()
              ? $r('app.color.ag_text_on_accent') : $r('app.color.ag_text_tertiary'))
            .fontSize(FontSize.body)
            .enabled(this.store.canMerge())
            .onClick(() => {
              this.openMergeSheet();
            })
            .id('pr_bottom_merge')
        }
        .width('100%')

        if (!this.store.canMerge()) {
          Text(this.store.mergeBlockedReason())
            .fontSize(10)
            .fontColor($r('app.color.ag_text_tertiary'))
            .width('100%')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .id('pr_merge_hint')
        }

        Button('关闭 Pull Request')
          .width('100%')
          .height(40)
          .borderRadius(Radius.chip + 2)
          .backgroundColor($r('app.color.ag_surface_sunken'))
          .fontColor(this.store.canClose()
            ? $r('app.color.ag_error') : $r('app.color.ag_text_tertiary'))
          .fontSize(FontSize.caption)
          .enabled(this.store.canClose())
          .onClick(() => {
            this.openCloseSheet();
          })
          .id('pr_bottom_close')

        if (!this.store.canClose() && !this.store.canCheckStatus()
          && this.store.closeBlockedReason().length > 0) {
          Text(this.store.closeBlockedReason())
            .fontSize(10)
            .fontColor($r('app.color.ag_text_tertiary'))
            .width('100%')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .id('pr_close_hint')
        }
      }
    }
    .width('100%')
    .padding({
      left: Dimens.lg,
      right: Dimens.lg,
      top: Dimens.sm,
      bottom: this.metrics.bottomInsetVp + Dimens.md
    })
    .backgroundColor($r('app.color.ag_surface'))
  }


  @Builder
  collaborationOverlay(): void {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Color.Black)
        .opacity(0.28)
        .onClick(() => {
          this.showCollaboration = false;
        })

      PullRequestCollaborationSheet({
        store: this.store,
        onClose: () => {
          this.showCollaboration = false;
        }
      })
        .height('90%')
        .padding({ bottom: this.metrics.bottomInsetVp })
        .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 24 })))
    }
    .width('100%')
    .height('100%')
    .id('pr_roles_overlay')
  }

  @Builder
  sheetOverlay(): void {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Color.Black)
        .opacity(0.28)
        .onClick(() => {
          this.closeSheet();
        })

      PullRequestActionSheet({
        kind: this.sheetKind,
        prNumber: this.ref.number,
        headSha: this.sheetHeadSha,
        headRef: this.sheetHeadRef,
        baseRef: this.sheetBaseRef,
        mergeMethod: this.sheetMergeMethod,
        busy: this.store.approving || this.store.merging || this.store.closing,
        errorMessage: this.sheetKind === PullRequestActionSheetKind.Approve
          ? this.store.approvalErrorMessage
          : (this.sheetKind === PullRequestActionSheetKind.Merge
            ? this.store.mergeErrorMessage : this.store.closeErrorMessage),
        onConfirm: () => {
          this.confirmSheet();
        },
        onCancel: () => {
          this.closeSheet();
        }
      })
        .padding({ bottom: this.metrics.bottomInsetVp })
        .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 24 })))
    }
    .width('100%')
    .height('100%')
    .id('pr_action_overlay')
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Bottom }) {
        Column() {
          Blank()
            .width('100%')
            .height(this.metrics.topInsetVp + 56)
          if (this.store.loadingDetail && this.store.detail === undefined) {
            LoadingView({ text: '正在加载 Pull Request 详情' })
          } else if (this.store.detail === undefined) {
            Column({ space: Dimens.sm }) {
              ErrorView({
                message: this.store.detailErrorMessage.length > 0
                  ? this.store.detailErrorMessage : '无法加载该 Pull Request。',
                retryable: false,
                viewId: 'pr_detail_error'
              })
              Button('重试加载 Pull Request')
                .height(36)
                .fontSize(FontSize.caption)
                .fontColor($r('app.color.ag_accent'))
                .backgroundColor($r('app.color.ag_accent_soft'))
                .onClick(() => {
                  this.store.refreshAll();
                })
            }
            .width('100%')
            .padding(Dimens.lg)
          } else {
            this.headerCard()
            this.tabsBar()
            Refresh({ refreshing: this.store.refreshing }) {
              Scroll(this.contentScroller) {
                Column({ space: Dimens.md }) {
                  if (this.store.detailErrorMessage.length > 0) {
                    ErrorView({
                      message: this.store.detailErrorMessage,
                      retryable: false,
                      fontSize: FontSize.caption,
                      padH: 0,
                      padV: 0,
                      viewId: 'pr_detail_partial_error'
                    })
                  }
                  this.activeTabContent()
                }
                .width('100%')
                .padding({ left: Dimens.lg, right: Dimens.lg, bottom: Dimens.xl })
              }
              .width('100%')
              .height('100%')
              .align(Alignment.TopStart)
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.Spring)
              .id('pr_detail_scroll')
            }
            .layoutWeight(1)
            .width('100%')
            .onRefreshing(() => {
              this.store.refreshAll();
            })
            .id('pr_detail_refresh')
            this.bottomBar()
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor($r('app.color.ag_background'))

        if (this.showSheet) {
          this.sheetOverlay()
        }
        if (this.showCollaboration) {
          this.collaborationOverlay()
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
          mainTitle: this.pageTitle(),
          subTitle: this.ref.owner + '/' + this.ref.repo,
          mainTitleId: 'pr_title'
        },
        menu: this.webMenu()
      }
    })
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .bindToScrollable([this.contentScroller])
    .onBackPressed(() => {
      if (this.showCollaboration) {
        this.showCollaboration = false;
        return true;
      }
      if (this.showSheet) {
        this.closeSheet();
        return true;
      }
      this.onBack();
      return true;
    })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .width('100%')
    .height('100%')
    .id('pr_detail_page')
  }
}
