import { Dimens, FontSize, Radius } from './DesignTokens';
import {
  CollaborationRole,
  PullRequestPolicyUpdate
} from '../model/PullRequestSettings';
import {
  EmptyPullRequestDetailStore,
  PullRequestDetailStore
} from '../viewmodel/PullRequestDetailStore';

@ComponentV2
struct RoleMemberList {
  @Param logins: string[] = [];
  @Param role: CollaborationRole = CollaborationRole.Assignee;
  @Param managing: boolean = false;
  @Param onRemove: (login: string) => void = (_login: string): void => {};

  build() {
    if (this.logins.length === 0) {
      Text('暂无')
        .fontSize(FontSize.caption)
        .fontColor($r('app.color.ag_text_tertiary'))
        .width('100%')
    } else {
      ForEach(this.logins, (login: string) => {
        Row({ space: Dimens.sm }) {
          Text('@' + login)
            .fontSize(FontSize.caption)
            .fontColor($r('app.color.ag_text_primary'))
            .layoutWeight(1)
          Button('移除')
            .height(30)
            .fontSize(10)
            .backgroundColor($r('app.color.ag_surface_sunken'))
            .fontColor($r('app.color.ag_text_secondary'))
            .enabled(!this.managing)
            .onClick(() => {
              this.onRemove(login);
            })
            .id('pr_role_remove_' + this.role + '_' + login)
        }
        .width('100%')
      }, (login: string) => login)
    }
  }
}

@ComponentV2
struct RoleAddRow {
  @Param role: CollaborationRole = CollaborationRole.Assignee;
  @Param placeholder: string = '';
  @Param managing: boolean = false;
  @Param onAdd: (logins: string) => Promise<boolean> =
    (_logins: string): Promise<boolean> => Promise.resolve(false);
  @Local value: string = '';

  build() {
    Row({ space: Dimens.sm }) {
      TextInput({ text: this.value, placeholder: this.placeholder })
        .layoutWeight(1)
        .height(38)
        .fontSize(FontSize.caption)
        .backgroundColor($r('app.color.ag_surface_sunken'))
        .borderRadius(Radius.chip)
        .enabled(!this.managing)
        .onChange((next: string) => {
          this.value = next;
        })
        .id('pr_role_input_' + this.role)
      Button('添加')
        .height(38)
        .fontSize(FontSize.caption)
        .backgroundColor($r('app.color.ag_accent'))
        .fontColor($r('app.color.ag_text_on_accent'))
        .enabled(!this.managing)
        .onClick(() => {
          const submitted = this.value;
          this.onAdd(submitted).then((added: boolean) => {
            if (added && this.value === submitted) {
              this.value = '';
            }
          });
        })
        .id('pr_role_add_' + this.role)
    }
    .width('100%')
  }
}

/** Bottom sheet for assigning collaboration roles and editing minimum counts. */
@ComponentV2
export struct PullRequestCollaborationSheet {
  @Param store: PullRequestDetailStore = new EmptyPullRequestDetailStore();
  @Param onClose: () => void = (): void => {};

  @Local mergerInput: string = '';
  @Local reviewersCount: string = '0';
  @Local approversCount: string = '0';
  @Local testersCount: string = '0';
  @Local policySynced: boolean = false;

  aboutToAppear(): void {
    this.store.loadPolicy().then((loaded: boolean) => {
      if (loaded) {
        this.syncPolicy();
      }
    });
  }

  @Monitor('store.policy')
  onPolicyChanged(): void {
    this.syncPolicy();
  }

  private syncPolicy(): void {
    const policy = this.store.policy;
    if (policy === undefined) {
      this.policySynced = false;
      return;
    }
    this.reviewersCount = policy.requiredReviewers.toString();
    this.approversCount = policy.requiredApprovers.toString();
    this.testersCount = policy.requiredTesters.toString();
    this.policySynced = true;
  }

  private approverLogins(): string[] {
    const result: string[] = [];
    for (const approver of this.store.detailView().assignees) {
      result.push(approver.login);
    }
    return result;
  }

  private reviewerLogins(): string[] {
    const result: string[] = [];
    for (const reviewer of this.store.detailView().approvalReviewers) {
      result.push(reviewer.login);
    }
    return result;
  }

  private testers(): string[] {
    return this.store.detailView().testers;
  }

  private countValue(value: string): number {
    const parsed = Number(value);
    return Number.isFinite(parsed) && parsed > 0 ? Math.floor(parsed) : 0;
  }

  private saveRequirements(): void {
    const reviewers = Math.min(5, this.countValue(this.reviewersCount));
    const update = new PullRequestPolicyUpdate(reviewers,
      this.countValue(this.approversCount), this.countValue(this.testersCount));
    this.store.savePolicy(update).then((saved: boolean) => {
      if (saved) {
        this.syncPolicy();
      }
    });
  }

  @Builder
  sectionTitle(title: string): void {
    Text(title)
      .fontSize(10)
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.ag_text_tertiary'))
      .width('100%')
  }

  build() {
    Column({ space: Dimens.md }) {
      Row() {
        Text('协作管理')
          .fontSize(FontSize.title)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.ag_text_primary'))
          .layoutWeight(1)
        Button('完成')
          .height(40)
          .fontSize(FontSize.caption)
          .backgroundColor($r('app.color.ag_accent_soft'))
          .fontColor($r('app.color.ag_accent'))
          .onClick(() => {
            this.onClose();
          })
          .id('pr_roles_done')
      }
      .width('100%')

      Scroll() {
        Column({ space: Dimens.md }) {
          this.sectionTitle('审查人（Approver）')
          RoleMemberList({ logins: this.approverLogins(), role: CollaborationRole.Assignee,
            managing: this.store.managingRoles,
            onRemove: (login: string) => {
              this.store.removeRole(CollaborationRole.Assignee, login);
            }
          })
          RoleAddRow({ role: CollaborationRole.Assignee, placeholder: '登录名，逗号分隔',
            managing: this.store.managingRoles,
            onAdd: (logins: string) => this.store.addRole(CollaborationRole.Assignee, logins)
          })

          this.sectionTitle('评审人（Reviewer，网页通过评审）')
          RoleMemberList({ logins: this.reviewerLogins(), role: CollaborationRole.Reviewer,
            managing: this.store.managingRoles,
            onRemove: (login: string) => {
              this.store.removeRole(CollaborationRole.Reviewer, login);
            }
          })
          RoleAddRow({ role: CollaborationRole.Reviewer, placeholder: '登录名，逗号分隔',
            managing: this.store.managingRoles,
            onAdd: (logins: string) => this.store.addRole(CollaborationRole.Reviewer, logins)
          })

          this.sectionTitle('测试人')
          RoleMemberList({ logins: this.testers(), role: CollaborationRole.Tester,
            managing: this.store.managingRoles,
            onRemove: (login: string) => {
              this.store.removeRole(CollaborationRole.Tester, login);
            }
          })
          RoleAddRow({ role: CollaborationRole.Tester, placeholder: '登录名，逗号分隔',
            managing: this.store.managingRoles,
            onAdd: (logins: string) => this.store.addRole(CollaborationRole.Tester, logins)
          })

          this.sectionTitle('合并人（Merger）')
          TextInput({ text: this.mergerInput, placeholder: '登录名，逗号分隔（会覆盖现有合并人）' })
            .height(38)
            .fontSize(FontSize.caption)
            .backgroundColor($r('app.color.ag_surface_sunken'))
            .borderRadius(Radius.chip)
            .enabled(!this.store.managingRoles)
            .onChange((next: string) => {
              this.mergerInput = next;
            })
            .id('pr_mergers_input')
          Button('设置合并人')
            .width('100%')
            .height(38)
            .fontSize(FontSize.caption)
            .backgroundColor($r('app.color.ag_surface_sunken'))
            .fontColor($r('app.color.ag_text_primary'))
            .enabled(!this.store.managingRoles)
            .onClick(() => {
              const submitted = this.mergerInput;
              this.store.saveMergers(submitted).then((saved: boolean) => {
                if (saved && this.mergerInput === submitted) {
                  this.mergerInput = '';
                }
              });
            })
            .id('pr_mergers_save')
          Text('合并人列表由服务端保存，详情页不回显。')
            .fontSize(9)
            .fontColor($r('app.color.ag_text_tertiary'))
            .width('100%')

          Divider().color($r('app.color.ag_separator'))
          this.sectionTitle('最低要求（仓库级）')
          Row({ space: Dimens.sm }) {
            Text('评审人 0-5')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_text_secondary'))
              .layoutWeight(1)
            TextInput({ text: this.reviewersCount })
              .width(64)
              .height(34)
              .type(InputType.Number)
              .fontSize(FontSize.caption)
              .backgroundColor($r('app.color.ag_surface_sunken'))
              .enabled(!this.store.policyLoading)
              .onChange((next: string) => {
                this.reviewersCount = next;
              })
              .id('pr_policy_reviewers')
          }
          .width('100%')
          Row({ space: Dimens.sm }) {
            Text('审查人')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_text_secondary'))
              .layoutWeight(1)
            TextInput({ text: this.approversCount })
              .width(64)
              .height(34)
              .type(InputType.Number)
              .fontSize(FontSize.caption)
              .backgroundColor($r('app.color.ag_surface_sunken'))
              .enabled(!this.store.policyLoading)
              .onChange((next: string) => {
                this.approversCount = next;
              })
              .id('pr_policy_approvers')
          }
          .width('100%')
          Row({ space: Dimens.sm }) {
            Text('测试人')
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_text_secondary'))
              .layoutWeight(1)
            TextInput({ text: this.testersCount })
              .width(64)
              .height(34)
              .type(InputType.Number)
              .fontSize(FontSize.caption)
              .backgroundColor($r('app.color.ag_surface_sunken'))
              .enabled(!this.store.policyLoading)
              .onChange((next: string) => {
                this.testersCount = next;
              })
              .id('pr_policy_testers')
          }
          .width('100%')
          Button(this.store.policyLoading ? '保存中' : '保存最低要求')
            .width('100%')
            .height(40)
            .fontSize(FontSize.caption)
            .backgroundColor($r('app.color.ag_accent'))
            .fontColor($r('app.color.ag_text_on_accent'))
            .enabled(!this.store.policyLoading && this.policySynced)
            .onClick(() => {
              this.saveRequirements();
            })
            .id('pr_policy_save')

          if (this.store.manageError.length > 0) {
            Text(this.store.manageError)
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_error'))
              .width('100%')
              .id('pr_roles_error')
          } else if (this.store.manageMessage.length > 0) {
            Text(this.store.manageMessage)
              .fontSize(FontSize.caption)
              .fontColor($r('app.color.ag_success'))
              .width('100%')
              .id('pr_roles_message')
          }
        }
        .width('100%')
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .padding({ left: Dimens.lg, right: Dimens.lg, top: Dimens.lg, bottom: Dimens.xl })
    .backgroundColor($r('app.color.ag_surface'))
    .borderRadius({ topLeft: Radius.card + 8, topRight: Radius.card + 8 })
    .id('pr_roles_sheet')
  }
}
