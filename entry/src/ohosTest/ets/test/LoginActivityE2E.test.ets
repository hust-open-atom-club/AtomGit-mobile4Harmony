import { describe, it, expect } from '@ohos/hypium';
import { Driver, ON } from '@kit.TestKit';

import {
  E2E_PERSONAL_TITLE,
  E2E_PROJECT_TITLE,
  E2E_TOKEN,
  E2E_TODO_ISSUE_TITLE,
  E2E_TODO_OWNED_ISSUE_TITLE,
  E2E_TODO_OWNED_PULL_TITLE,
  E2E_TODO_PULL_TITLE
} from '../testability/E2EFakes';

const UI_WAIT_MS: number = 10000;

export default function loginActivityE2E() {
  describe('LoginActivityE2E', () => {
    it('logs_in_and_opens_activity_and_todo_worklists', 0, async () => {
      const driver = Driver.create();
      const input = await driver.waitForComponent(ON.id('login_token_input'), UI_WAIT_MS);
      await input.inputText(E2E_TOKEN);
      await driver.pressBack();

      const submit = await driver.waitForComponent(ON.id('login_submit'), UI_WAIT_MS);
      await submit.click();

      await driver.waitForComponent(ON.id('activity_page'), UI_WAIT_MS);
      await driver.assertComponentExist(ON.text(E2E_PERSONAL_TITLE));

      const projects = await driver.waitForComponent(ON.id('topbar_segment_1'), UI_WAIT_MS);
      await projects.click();
      await driver.waitForComponent(ON.text(E2E_PROJECT_TITLE), UI_WAIT_MS);

      const openTodo = await driver.waitForComponent(ON.id('e2e_open_todo_root'), UI_WAIT_MS);
      await openTodo.click();
      await driver.waitForComponent(ON.id('todo_page'), UI_WAIT_MS);

      const issues = await driver.waitForComponent(ON.id('todo_open_issues'), UI_WAIT_MS);
      await issues.click();
      await driver.waitForComponent(ON.id('todo_worklist_page_issues'), UI_WAIT_MS);
      await driver.waitForComponent(ON.text(E2E_TODO_ISSUE_TITLE), UI_WAIT_MS);
      await driver.waitForComponent(ON.id('todo_repository_discovery_error'), UI_WAIT_MS);
      const discoveryRetry = await driver.waitForComponent(ON.id('todo_repository_discovery_retry'), UI_WAIT_MS);
      await discoveryRetry.click();
      await driver.waitForComponent(ON.text(E2E_TODO_OWNED_ISSUE_TITLE), UI_WAIT_MS);
      expect(await driver.findComponent(ON.id('todo_repository_discovery_error'))).assertNull();

      const filterMenu = await driver.waitForComponent(ON.id('todo_filter_menu'), UI_WAIT_MS);
      await filterMenu.click();
      await driver.waitForComponent(ON.id('todo_filter_sheet'), UI_WAIT_MS);
      const ownedFilter = await driver.waitForComponent(ON.id('todo_filter_owned_projects'), UI_WAIT_MS);
      await ownedFilter.click();
      const ownedDone = await driver.waitForComponent(ON.id('todo_filter_done'), UI_WAIT_MS);
      await ownedDone.click();
      await driver.waitForComponent(ON.text(E2E_TODO_OWNED_ISSUE_TITLE), UI_WAIT_MS);
      expect(await driver.findComponent(ON.text(E2E_TODO_ISSUE_TITLE))).assertNull();

      const assignedMenu = await driver.waitForComponent(ON.id('todo_filter_menu'), UI_WAIT_MS);
      await assignedMenu.click();
      const assignedFilter = await driver.waitForComponent(ON.id('todo_filter_assigned'), UI_WAIT_MS);
      await assignedFilter.click();
      const assignedDone = await driver.waitForComponent(ON.id('todo_filter_done'), UI_WAIT_MS);
      await assignedDone.click();
      await driver.waitForComponent(ON.text(E2E_TODO_ISSUE_TITLE), UI_WAIT_MS);
      expect(await driver.findComponent(ON.text(E2E_TODO_OWNED_ISSUE_TITLE))).assertNull();

      const allMenu = await driver.waitForComponent(ON.id('todo_filter_menu'), UI_WAIT_MS);
      await allMenu.click();
      const allFilter = await driver.waitForComponent(ON.id('todo_filter_all'), UI_WAIT_MS);
      await allFilter.click();
      const allDone = await driver.waitForComponent(ON.id('todo_filter_done'), UI_WAIT_MS);
      await allDone.click();
      await driver.waitForComponent(ON.text(E2E_TODO_OWNED_ISSUE_TITLE), UI_WAIT_MS);

      await driver.pressBack();
      await driver.waitForComponent(ON.id('todo_page'), UI_WAIT_MS);

      const pulls = await driver.waitForComponent(ON.id('todo_open_pull_requests'), UI_WAIT_MS);
      await pulls.click();
      await driver.waitForComponent(ON.id('todo_worklist_page_pull_requests'), UI_WAIT_MS);
      await driver.waitForComponent(ON.text(E2E_TODO_PULL_TITLE), UI_WAIT_MS);
      await driver.assertComponentExist(ON.text(E2E_TODO_OWNED_PULL_TITLE));

      const reviewMenu = await driver.waitForComponent(ON.id('todo_filter_menu'), UI_WAIT_MS);
      await reviewMenu.click();
      const reviewFilter = await driver.waitForComponent(ON.id('todo_filter_to_review'), UI_WAIT_MS);
      await reviewFilter.click();
      const reviewDone = await driver.waitForComponent(ON.id('todo_filter_done'), UI_WAIT_MS);
      await reviewDone.click();
      await driver.waitForComponent(ON.id('todo_worklist_empty_pull_requests'), UI_WAIT_MS);
      expect(await driver.findComponent(ON.text(E2E_TODO_PULL_TITLE))).assertNull();

      const restoreMenu = await driver.waitForComponent(ON.id('todo_filter_menu'), UI_WAIT_MS);
      await restoreMenu.click();
      const restoreFilter = await driver.waitForComponent(ON.id('todo_filter_all'), UI_WAIT_MS);
      await restoreFilter.click();
      const restoreDone = await driver.waitForComponent(ON.id('todo_filter_done'), UI_WAIT_MS);
      await restoreDone.click();
      await driver.waitForComponent(ON.text(E2E_TODO_PULL_TITLE), UI_WAIT_MS);

      await driver.pressBack();
      await driver.waitForComponent(ON.id('todo_page'), UI_WAIT_MS);

      const emptyOwned = await driver.waitForComponent(ON.id('e2e_open_empty_owned'), UI_WAIT_MS);
      await emptyOwned.click();
      await driver.waitForComponent(ON.id('todo_worklist_refresh_issues'), UI_WAIT_MS);
      const loadMore = await driver.findComponent(ON.id('todo_worklist_load_more_issues'));
      if (loadMore !== null) {
        await loadMore.click();
      }
      await driver.waitForComponent(ON.text(E2E_TODO_OWNED_ISSUE_TITLE), UI_WAIT_MS);
      await driver.pressBack();
      await driver.waitForComponent(ON.id('todo_page'), UI_WAIT_MS);

      const emptyFailure = await driver.waitForComponent(ON.id('e2e_open_empty_failure'), UI_WAIT_MS);
      await emptyFailure.click();
      await driver.waitForComponent(ON.id('todo_worklist_empty_issues'), UI_WAIT_MS);
      await driver.assertComponentExist(ON.id('todo_worklist_refresh_issues'));
      const sourceRetry = await driver.waitForComponent(ON.id('todo_worklist_retry_issues'), UI_WAIT_MS);
      await sourceRetry.click();
      await driver.waitForComponent(ON.text(E2E_TODO_ISSUE_TITLE), UI_WAIT_MS);
      expect(await driver.findComponent(ON.id('todo_worklist_retry_issues'))).assertNull();
      await driver.pressBack();
      await driver.waitForComponent(ON.id('todo_page'), UI_WAIT_MS);
    });
  });
}
