import { describe, it, expect } from '@ohos/hypium';

import { RepositoryItemKind, RepositoryItemRef } from '../main/ets/model/CollaborationEntities';
import { IssueDto, PullRequestDto } from '../main/ets/model/CollaborationDtos';
import {
  mergeTodoItems,
  projectTodoItems,
  relativeTodoTime,
  sortTodoItems,
  TodoFilter,
  TodoListItem,
  TodoListKind,
  TodoRelation,
  todoFilterOptions,
  todoRelationLabel,
  todoRelations,
  todoRowKey,
  todoStatusSummary
} from '../main/ets/model/TodoWorkbench';
import { AppRoute, AppRouteName, TodoListParams } from '../main/ets/navigation/AppRoute';

function todoItem(kind: RepositoryItemKind, number: number, updatedAt: string,
  relations: TodoRelation[], title: string = ''): TodoListItem {
  return new TodoListItem(kind, new RepositoryItemRef('owner', 'repo', number),
    title.length > 0 ? title : 'Item ' + number.toString(), 'open', updatedAt, relations);
}

export default function todoWorkbenchTest() {
  describe('TodoWorkbench', () => {
    it('deduplicates_items_and_merges_relation_reasons', 0, () => {
      const older = new TodoListItem(RepositoryItemKind.PullRequest,
        new RepositoryItemRef('owner', 'repo', 12), 'Older title', 'open',
        '2026-11-24T08:00:00Z', [TodoRelation.Assigned], 'author', [], [], 1, ['bug']);
      const newer = new TodoListItem(RepositoryItemKind.PullRequest,
        new RepositoryItemRef('owner', 'repo', 12), 'Newer title', 'open',
        '2026-11-24T09:00:00Z',
        [TodoRelation.ReviewRequested, TodoRelation.ApprovalRequested],
        'author', [], ['reviewer'], 3, ['bug', 'priority']);

      const merged = mergeTodoItems([older], [newer]);

      expect(merged.length).assertEqual(1);
      expect(merged[0].title).assertEqual('Newer title');
      expect(merged[0].comments).assertEqual(3);
      expect(merged[0].labels.length).assertEqual(2);
      expect(merged[0].relations.length).assertEqual(3);
      expect(merged[0].relations[0]).assertEqual(TodoRelation.Assigned);
    });

    it('handles_missing_authors_and_trims_metadata', 0, () => {
      const withoutAuthor = new TodoListItem(RepositoryItemKind.Issue,
        new RepositoryItemRef('owner', 'repo', 5), 'Missing author', 'open',
        '2026-11-24T08:00:00Z', [TodoRelation.OwnedProject], '',
        [], [], 0, [' bug ', '', 'bug']);
      const withAuthor = new TodoListItem(RepositoryItemKind.Issue,
        new RepositoryItemRef('owner', 'repo', 5), 'With author', 'open',
        '2026-11-24T09:00:00Z', [TodoRelation.Assigned], 'other-author');

      const merged = mergeTodoItems([withoutAuthor], [withAuthor]);

      expect(merged.length).assertEqual(1);
      expect(merged[0].author).assertEqual('other-author');
      expect(merged[0].labels.length).assertEqual(1);
      expect(merged[0].labels[0]).assertEqual('bug');
      expect(merged[0].relations.length).assertEqual(2);
    });

    it('orders_assigned_review_owned_and_created_items', 0, () => {
      const created = todoItem(RepositoryItemKind.Issue, 4, '2026-11-24T12:00:00Z',
        [TodoRelation.CreatedByMe]);
      const owned = todoItem(RepositoryItemKind.Issue, 3, '2026-11-24T11:00:00Z',
        [TodoRelation.OwnedProject]);
      const review = todoItem(RepositoryItemKind.PullRequest, 2, '2026-11-24T10:00:00Z',
        [TodoRelation.ReviewRequested]);
      const assigned = todoItem(RepositoryItemKind.Issue, 1, '2026-11-24T09:00:00Z',
        [TodoRelation.Assigned]);

      const sorted = sortTodoItems([created, owned, review, assigned]);

      expect(sorted[0].ref.number).assertEqual(1);
      expect(sorted[1].ref.number).assertEqual(2);
      expect(sorted[2].ref.number).assertEqual(3);
      expect(sorted[3].ref.number).assertEqual(4);
    });

    it('uses_update_time_within_the_same_relation_priority', 0, () => {
      const older = todoItem(RepositoryItemKind.Issue, 1, '2026-11-24T09:00:00Z',
        [TodoRelation.Assigned]);
      const newer = todoItem(RepositoryItemKind.Issue, 2, '2026-11-24T10:00:00Z',
        [TodoRelation.Assigned]);

      const sorted = sortTodoItems([older, newer]);

      expect(sorted[0].ref.number).assertEqual(2);
      expect(sorted[1].ref.number).assertEqual(1);
    });

    it('defines_kind_specific_filter_options', 0, () => {
      const issueOptions = todoFilterOptions(TodoListKind.Issues);
      const pullOptions = todoFilterOptions(TodoListKind.PullRequests);

      expect(issueOptions.length).assertEqual(4);
      expect(pullOptions.length).assertEqual(6);
      expect(issueOptions.map((option) => option.value).indexOf(TodoFilter.ToReview) < 0)
        .assertTrue();
      expect(pullOptions.map((option) => option.value).indexOf(TodoFilter.ToReview) >= 0)
        .assertTrue();
      expect(pullOptions.map((option) => option.value).indexOf(TodoFilter.ToApprove) >= 0)
        .assertTrue();
    });

    it('projects_items_by_relation_filter', 0, () => {
      const assigned = todoItem(RepositoryItemKind.Issue, 1, '2026-11-24T09:00:00Z',
        [TodoRelation.Assigned]);
      const waiting = todoItem(RepositoryItemKind.PullRequest, 2, '2026-11-24T10:00:00Z',
        [TodoRelation.ApprovalRequested, TodoRelation.ReviewRequested]);
      const owned = todoItem(RepositoryItemKind.Issue, 3, '2026-11-24T11:00:00Z',
        [TodoRelation.OwnedProject]);
      const created = todoItem(RepositoryItemKind.Issue, 4, '2026-11-24T12:00:00Z',
        [TodoRelation.CreatedByMe]);

      expect(projectTodoItems([assigned, waiting, owned, created], TodoFilter.All).length)
        .assertEqual(4);
      expect(projectTodoItems([assigned, waiting, owned, created], TodoFilter.Assigned)[0].ref.number)
        .assertEqual(1);
      expect(projectTodoItems([assigned, waiting, owned, created], TodoFilter.ToReview)[0].ref.number)
        .assertEqual(2);
      expect(projectTodoItems([assigned, waiting, owned, created], TodoFilter.ToApprove)[0].ref.number)
        .assertEqual(2);
      expect(projectTodoItems([assigned, waiting, owned, created], TodoFilter.OwnedProjects)[0].ref.number)
        .assertEqual(3);
      expect(projectTodoItems([assigned, waiting, owned, created], TodoFilter.CreatedByMe)[0].ref.number)
        .assertEqual(4);
    });

    it('formats_relative_time_and_status_metadata', 0, () => {
      const now = new Date('2026-11-24T12:00:00Z');
      const item = new TodoListItem(RepositoryItemKind.PullRequest,
        new RepositoryItemRef('owner', 'repo', 8), 'Fix status', 'open',
        '2026-11-24T10:30:00Z', [TodoRelation.ReviewRequested], 'author', [], ['reviewer'],
        2, [], 'Waiting for review');

      expect(relativeTodoTime(item.updatedAt, now)).assertEqual('1 小时前');
      expect(todoRelations(item)[0]).assertEqual(TodoRelation.ReviewRequested);
      expect(todoRelationLabel(todoRelations(item)[0])).assertEqual('待 Review');
      expect(todoStatusSummary(item, now).indexOf('待 Review') < 0).assertTrue();
      expect(todoStatusSummary(item, now).indexOf('2 条评论') >= 0).assertTrue();

      const openIssue = new TodoListItem(RepositoryItemKind.Issue,
        new RepositoryItemRef('owner', 'repo', 7), 'Open issue', 'open',
        '2026-11-24T10:30:00Z', [TodoRelation.Assigned]);
      expect(todoStatusSummary(openIssue, now).indexOf('开启中') >= 0).assertTrue();
    });

    it('takes_draft_state_from_the_newer_source_snapshot', 0, () => {
      const olderDraft = new TodoListItem(RepositoryItemKind.PullRequest,
        new RepositoryItemRef('owner', 'repo', 12), 'Draft', 'open',
        '2026-11-24T08:00:00Z', [TodoRelation.Assigned], 'author', [], [], 0, [], '', true);
      const readyNewer = new TodoListItem(RepositoryItemKind.PullRequest,
        new RepositoryItemRef('owner', 'repo', 12), 'Ready', 'open',
        '2026-11-24T09:00:00Z', [TodoRelation.ReviewRequested], 'author', [], [], 0, [],
        '等待 Review', false);
      const merged = mergeTodoItems([olderDraft], [readyNewer]);
      expect(merged.length).assertEqual(1);
      expect(merged[0].draft).assertFalse();
      expect(merged[0].reviewState).assertEqual('等待 Review');
      const reDrafted = new TodoListItem(RepositoryItemKind.PullRequest,
        new RepositoryItemRef('owner', 'repo', 12), 'Drafted again', 'open',
        '2026-11-24T10:00:00Z', [TodoRelation.ReviewRequested], 'author', [], [], 0, [],
        '等待 Review', true);
      const mergedAgain = mergeTodoItems(merged, [reDrafted]);
      expect(mergedAgain[0].draft).assertTrue();
    });

    it('orders_relation_reasons_by_priority', 0, () => {
      const item = new TodoListItem(RepositoryItemKind.PullRequest,
        new RepositoryItemRef('owner', 'repo', 9), 'Ordered reasons', 'open',
        '2026-11-24T08:00:00Z',
        [TodoRelation.OwnedProject, TodoRelation.ApprovalRequested, TodoRelation.Assigned]);

      const relations = todoRelations(item);

      expect(relations.length).assertEqual(3);
      expect(relations[0]).assertEqual(TodoRelation.Assigned);
      expect(relations[1]).assertEqual(TodoRelation.ApprovalRequested);
      expect(relations[2]).assertEqual(TodoRelation.OwnedProject);
    });

    it('changes_row_render_key_when_rendered_content_changes', 0, () => {
      const ref = new RepositoryItemRef('owner', 'repo', 12);
      const base = new TodoListItem(RepositoryItemKind.PullRequest, ref, 'Title', 'open',
        '2026-11-24T08:00:00Z',
        [TodoRelation.ReviewRequested, TodoRelation.ApprovalRequested],
        'author', [], [], 2, [], '等待 Review', false);
      const copy = new TodoListItem(RepositoryItemKind.PullRequest, ref, 'Title', 'open',
        '2026-11-24T08:00:00Z',
        [TodoRelation.ApprovalRequested, TodoRelation.ReviewRequested],
        'author', [], [], 2, [], '等待 Review', false);
      const retitled = new TodoListItem(RepositoryItemKind.PullRequest, ref, 'New title', 'open',
        '2026-11-24T08:00:00Z',
        [TodoRelation.ReviewRequested, TodoRelation.ApprovalRequested],
        'author', [], [], 2, [], '等待 Review', false);
      const fewerReasons = new TodoListItem(RepositoryItemKind.PullRequest, ref, 'Title', 'open',
        '2026-11-24T08:00:00Z', [TodoRelation.ReviewRequested],
        'author', [], [], 2, [], '等待 Review', false);
      const moreComments = new TodoListItem(RepositoryItemKind.PullRequest, ref, 'Title', 'open',
        '2026-11-24T08:00:00Z',
        [TodoRelation.ReviewRequested, TodoRelation.ApprovalRequested],
        'author', [], [], 3, [], '等待 Review', false);
      const updatedLater = new TodoListItem(RepositoryItemKind.PullRequest, ref, 'Title', 'open',
        '2026-11-24T09:00:00Z',
        [TodoRelation.ReviewRequested, TodoRelation.ApprovalRequested],
        'author', [], [], 2, [], '等待 Review', false);
      const reviewed = new TodoListItem(RepositoryItemKind.PullRequest, ref, 'Title', 'open',
        '2026-11-24T08:00:00Z',
        [TodoRelation.ReviewRequested, TodoRelation.ApprovalRequested],
        'author', [], [], 2, [], 'Review 已通过', false);
      const drafted = new TodoListItem(RepositoryItemKind.PullRequest, ref, 'Title', 'open',
        '2026-11-24T08:00:00Z',
        [TodoRelation.ReviewRequested, TodoRelation.ApprovalRequested],
        'author', [], [], 2, [], '等待 Review', true);
      const closed = new TodoListItem(RepositoryItemKind.PullRequest, ref, 'Title', 'closed',
        '2026-11-24T08:00:00Z',
        [TodoRelation.ReviewRequested, TodoRelation.ApprovalRequested],
        'author', [], [], 2, [], '等待 Review', false);

      expect(base.key()).assertEqual(copy.key());
      expect(todoRowKey(base)).assertEqual(todoRowKey(copy));
      expect(todoRowKey(retitled) !== todoRowKey(base)).assertTrue();
      expect(todoRowKey(fewerReasons) !== todoRowKey(base)).assertTrue();
      expect(todoRowKey(moreComments) !== todoRowKey(base)).assertTrue();
      expect(todoRowKey(updatedLater) !== todoRowKey(base)).assertTrue();
      expect(todoRowKey(reviewed) !== todoRowKey(base)).assertTrue();
      expect(todoRowKey(drafted) !== todoRowKey(base)).assertTrue();
      expect(todoRowKey(closed) !== todoRowKey(base)).assertTrue();
    });

    it('covers_author_and_pull_request_list_fields', 0, () => {
      const issue: IssueDto = {
        user: { login: 'other-author' },
        assignees: [{ login: 'assigned-user' }],
        comments: 2
      };
      const pull: PullRequestDto = {
        user: { login: 'other-author' },
        assignees: [{ login: 'assigned-user' }],
        testers: [{ login: 'tester' }],
        draft: true,
        notes: 4
      };

      expect(issue.user === undefined ? '' : (issue.user.login ?? '')).assertEqual('other-author');
      expect(issue.comments).assertEqual(2);
      expect(pull.draft).assertTrue();
      expect(pull.notes).assertEqual(4);
      expect(pull.testers === undefined ? 0 : pull.testers.length).assertEqual(1);
    });

    it('creates_typed_todo_list_routes', 0, () => {
      const issues = AppRoute.todoIssues();
      const pulls = AppRoute.todoPullRequests();
      const issueParams = issues.params as TodoListParams;
      const pullParams = pulls.params as TodoListParams;

      expect(issues.name).assertEqual(AppRouteName.TodoIssues);
      expect(pulls.name).assertEqual(AppRouteName.TodoPullRequests);
      expect(issueParams.kind).assertEqual(TodoListKind.Issues);
      expect(pullParams.kind).assertEqual(TodoListKind.PullRequests);
    });
  });
}
