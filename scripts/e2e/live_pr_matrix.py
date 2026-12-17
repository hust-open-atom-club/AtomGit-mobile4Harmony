#!/usr/bin/env python3
"""Approval/merge scenario matrix for the live AtomGit mobile E2E.

Each scenario reseats the test-repo policy, prepares a pull request through the
API, restarts the production app, signs in with the required identity, and
asserts both the UI state and the server state. Tokens come from the macOS
keychain and are never printed.
"""
import base64
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

HDC = "/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc"
API = "https://api.atomgit.com/api/v5"
BASE_REPO = "Rourou2285/atomgit-mobile4harmony-test"
FORK_REPO = "2401_83776498/atomgit-mobile4harmony-test"
AUTHOR = "2401_83776498"
APPROVER = "Rourou2285"
T1 = subprocess.run(["security", "find-generic-password", "-s", "atomgit-mobile-e2e-pat", "-w"],
                    capture_output=True, text=True, check=True).stdout.strip()
T2 = subprocess.run(["security", "find-generic-password", "-s", "atomgit-mobile-e2e-pat-2", "-w"],
                    capture_output=True, text=True, check=True).stdout.strip()
TOKEN_LOGIN = {T1: APPROVER, T2: AUTHOR}


def hdc_result(*args):
    try:
        result = subprocess.run([HDC, *args], capture_output=True, text=True, timeout=60)
    except subprocess.TimeoutExpired:
        raise SystemExit("hdc command timed out") from None
    if result.returncode != 0:
        raise SystemExit(f"hdc command failed (exit {result.returncode})")
    return result


def hdc(*args):
    return hdc_result(*args).stdout


def api(path, token, method="GET", body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(API + path, data=data, method=method)
    req.add_header("Authorization", "Bearer " + token)
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            text = resp.read().decode()
            return resp.status, (json.loads(text) if text else {})
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read().decode() or "{}")


NEUTRAL_POLICY = {
    "approval_required_reviewers_enable": False,
    "approval_required_reviewers": 0,
    "approval_required_approvers": 0,
    "approval_required_testers": 0,
    "disable_merge_by_self": False,
    "merge_method": "merge",
}


def policy(**fields):
    payload = dict(NEUTRAL_POLICY)
    payload.update(fields)
    code, body = api(f"/repos/{BASE_REPO}/pull_request_settings", T1, "PUT", payload)
    if code != 200:
        raise SystemExit(f"policy update failed: {code} {body}")
    print(f"  policy: {payload}")


REMOTE_DUMP = "/data/local/tmp/e2e-live.json"
LOCAL_DUMP = "/tmp/e2e-live.json"


def dump():
    try:
        os.remove(LOCAL_DUMP)
    except FileNotFoundError:
        pass
    hdc_result("shell", "rm", "-f", REMOTE_DUMP)
    capture = hdc_result("shell", "uitest", "dumpLayout", "-p", REMOTE_DUMP)
    if capture.returncode != 0:
        raise SystemExit("layout capture failed")
    transfer = hdc_result("file", "recv", REMOTE_DUMP, LOCAL_DUMP)
    if transfer.returncode != 0:
        raise SystemExit("layout transfer failed")
    try:
        with open(LOCAL_DUMP) as handle:
            return json.load(handle)
    except (OSError, ValueError):
        raise SystemExit("layout dump unreadable") from None


def flatten(node, out):
    attrs = node.get("attributes", {})
    match = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", attrs.get("bounds", ""))
    if match:
        x1, y1, x2, y2 = map(int, match.groups())
        out.append({"id": attrs.get("id", ""), "text": attrs.get("text", ""),
                    "type": attrs.get("type", ""), "enabled": attrs.get("enabled", ""),
                    "center": ((x1 + x2) // 2, (y1 + y2) // 2)})
    for child in node.get("children", []):
        flatten(child, out)
    return out


def comps():
    return flatten(dump(), [])


def find(items, cid=None, contains=None):
    for item in items:
        if cid is not None and item["id"] != cid:
            continue
        if contains is not None and contains not in item["text"]:
            continue
        return item
    return None


def click(item):
    hdc("shell", "uitest", "uiInput", "click", str(item["center"][0]), str(item["center"][1]))


def wait_for(cid=None, contains=None, timeout=20.0, label=""):
    deadline = time.time() + timeout
    while time.time() < deadline:
        hit = find(comps(), cid=cid, contains=contains)
        if hit is not None:
            print(f"  found {label or cid or contains}")
            return hit
        time.sleep(0.6)
    print(f"  TIMEOUT: {label or cid or contains}")
    for item in comps()[:40]:
        print("   ", item["type"], item["id"], repr(item["text"]), item["center"])
    raise SystemExit(1)


def merge_enabled():
    hit = find(comps(), cid="pr_bottom_merge")
    return hit is not None and hit.get("enabled") == "true"


def wait_enabled(cid, timeout=30.0, label=""):
    deadline = time.time() + timeout
    while time.time() < deadline:
        hit = find(comps(), cid=cid)
        if hit is not None and hit.get("enabled") == "true":
            return hit
        time.sleep(0.6)
    print(f"  TIMEOUT waiting for {label or cid} to become enabled")
    raise SystemExit(1)


def pull_request_detail(number):
    code, detail = api(f"/repos/{BASE_REPO}/pulls/{number}", T1)
    if code != 200 or not isinstance(detail, dict) or "state" not in detail:
        raise SystemExit(f"pull request readback failed: {code}")
    return detail


def expect_merge_disabled(reason, seconds=6.0):
    deadline = time.time() + seconds
    while time.time() < deadline:
        if merge_enabled():
            raise SystemExit(reason)
        time.sleep(0.6)


def absent(cid, seconds=4.0):
    deadline = time.time() + seconds
    while time.time() < deadline:
        if find(comps(), cid=cid) is not None:
            return False
        time.sleep(0.6)
    return True


def wait_api(pred, number, timeout=40.0, label=""):
    deadline = time.time() + timeout
    detail = {}
    while time.time() < deadline:
        _, detail = api(f"/repos/{BASE_REPO}/pulls/{number}", T1)
        if pred(detail):
            print(f"  API confirmed: {label}")
            return detail
        time.sleep(1.0)
    print(f"  API TIMEOUT: {label} -> { {k: detail.get(k) for k in ('state','merged','assignees')} }")
    raise SystemExit(1)


def accepted(detail, login=APPROVER):
    return any(a.get("login") == login and a.get("accept") is True
               for a in detail.get("assignees") or [])


def merged(detail):
    return detail.get("merged") is True or (detail.get("state") or "").lower() == "merged"


def wait_for_any(cids, timeout=40.0, label=""):
    deadline = time.time() + timeout
    while time.time() < deadline:
        items = comps()
        for cid in cids:
            hit = find(items, cid=cid)
            if hit is not None:
                return hit
        time.sleep(0.6)
    print(f"  TIMEOUT: {label or cids}")
    raise SystemExit(1)


def scroll_wait(cid, timeout=30.0, label=""):
    deadline = time.time() + timeout
    while time.time() < deadline:
        hit = find(comps(), cid=cid)
        if hit is not None:
            return hit
        swipe_up()
    print(f"  TIMEOUT scrolling to {label or cid}")
    raise SystemExit(1)


def login_with_token(token):
    click(wait_for(cid="login_token_input", label="token input"))
    hdc("shell", "uitest", "uiInput", "text", token)
    hdc("shell", "uitest", "uiInput", "keyEvent", "Back")
    click(wait_for(cid="login_submit", label="login submit"))
    wait_for(cid="tab_todo", timeout=40, label="tab bar")


def active_login():
    click(wait_for(cid="tab_mine", label="tab_mine"))
    return wait_for(cid="mine_login", timeout=20, label="mine login")["text"].lstrip("@")


def logout_current():
    click(wait_for(cid="tab_mine", label="tab_mine"))
    click(scroll_wait(cid="mine_logout", label="mine logout"))
    wait_for(cid="login_token_input", timeout=20, label="login input")


def verify_active_login(expected):
    current = active_login()
    if current != expected:
        raise SystemExit(f"expected active login {expected}, got {current or '(empty)'}")
    print(f"  active login: {current}")


def restart_and_login(token):
    expected = TOKEN_LOGIN[token]
    hdc("shell", "aa", "force-stop", "com.atomgit.mobile")
    hdc("shell", "aa", "start", "-b", "com.atomgit.mobile", "-a", "EntryAbility")
    time.sleep(3)
    entry = wait_for_any(["login_token_input", "tab_todo"], timeout=40,
                         label="login or tab bar")
    if entry["id"] == "tab_todo":
        current = active_login()
        if current == expected:
            print(f"  active login: {current}")
            return
        print(f"  switching account {current or '(empty)'} -> {expected}")
        logout_current()
        login_with_token(token)
    else:
        login_with_token(token)
    verify_active_login(expected)


def open_all_prs():
    click(wait_for(cid="tab_todo", label="tab_todo"))
    click(wait_for(cid="todo_open_pull_requests", label="todo entry"))
    wait_for(cid="todo_worklist_page_pull_requests", timeout=20, label="PR worklist")


def swipe_up():
    hdc("shell", "uitest", "uiInput", "swipe", "660", "1700", "660", "600", "300")
    time.sleep(0.8)


def open_pr(title):
    for attempt in range(12):
        items = comps()
        hit = find(items, contains=title)
        if hit is not None and hit["center"][1] <= 2350:
            click(hit)
            wait_for(cid="pr_state_chip", timeout=30, label="detail header")
            return
        more = next((c for c in items if c["id"].startswith("todo_worklist_load_more")), None)
        if more is not None and more["center"][1] <= 2350:
            click(more)
            time.sleep(2.0)
        elif attempt == 0:
            time.sleep(4)
        else:
            swipe_up()
    raise SystemExit(f"row not found: {title}")


def make_fork_pr(tag, assignees=APPROVER, reviewers=None, testers=None, draft=None):
    suffix = str(int(time.time()))[-5:]
    branch = f"e2e/2026-12-04-{tag}-{suffix}"
    title = f"[E2E 2026-12-04] {tag} {suffix}"
    code, _ = api(f"/repos/{FORK_REPO}/branches", T2, "POST",
                  {"branch_name": branch, "refs": "main"})
    if code not in (200, 201, 400):
        raise SystemExit(f"branch create failed: {code}")
    content = base64.b64encode(f"{tag} {time.strftime('%FT%T')}\n".encode()).decode()
    code, body = api(f"/repos/{FORK_REPO}/contents/e2e/{tag}.md", T2, "POST",
                     {"message": f"Add {tag}", "content": content, "branch": branch})
    if code != 200:
        raise SystemExit(f"commit failed: {code} {body}")
    payload = {"title": title, "head": f"{AUTHOR}:{branch}", "base": "main"}
    if assignees:
        payload["assignees"] = assignees
    if testers:
        payload["testers"] = testers
    if draft is not None:
        payload["draft"] = draft
    code, body = api(f"/repos/{BASE_REPO}/pulls", T2, "POST", payload)
    if code != 200:
        raise SystemExit(f"PR create failed: {code} {body}")
    number = body.get("iid")
    if reviewers:
        code, body2 = api(f"/repos/{BASE_REPO}/pulls/{number}/reviewers", T1, "POST",
                          {"reviewers": reviewers, "add": True})
        if code != 200:
            raise SystemExit(f"reviewer add failed: {code} {body2}")
    print(f"  prepared PR #{number} ({tag})")
    return number, title, branch


def make_base_pr(tag):
    suffix = str(int(time.time() * 1000))[-7:]
    branch = f"e2e/2026-12-04-base-{tag}-{suffix}"
    title = f"[E2E 2026-12-04] base {tag} {suffix}"
    code, body = api(f"/repos/{BASE_REPO}/branches", T1, "POST",
                     {"branch_name": branch, "refs": "main"})
    if code not in (200, 400):
        raise SystemExit(f"base branch failed: {code} {body}")
    content = base64.b64encode(f"{tag} {suffix} {time.strftime('%FT%T')}\n".encode()).decode()
    code, body = api(f"/repos/{BASE_REPO}/contents/e2e/{tag}-{suffix}.md", T1, "POST",
                     {"message": f"Add {tag} {suffix}", "content": content, "branch": branch})
    if code != 200:
        raise SystemExit(f"base commit failed: {code} {body}")
    code, body = api(f"/repos/{BASE_REPO}/pulls", T1, "POST",
                     {"title": title, "head": branch, "base": "main"})
    if code != 200:
        raise SystemExit(f"base PR failed: {code} {body}")
    print(f"  prepared base PR #{body.get('iid')} ({tag})")
    return body.get("iid"), title, branch


def make_base_divergence(tag):
    suffix = str(int(time.time() * 1000))[-7:]
    content = base64.b64encode(
        f"divergence {tag} {suffix} {time.strftime('%FT%T')}\n".encode()).decode()
    code, body = api(f"/repos/{BASE_REPO}/contents/e2e/divergence-{tag}-{suffix}.md", T1, "POST",
                     {"message": f"Advance base main for {tag}", "content": content,
                      "branch": "main"})
    if code not in (200, 201):
        raise SystemExit(f"base divergence failed: {code} {body}")
    print(f"  advanced base main for {tag}")


def approve_accepts(number):
    click(wait_for(cid="pr_bottom_approve", label="Approve button"))
    click(wait_for(cid="pr_action_sheet_confirm", label="approve confirm"))
    wait_api(accepted, number, label="accept=true")


def merge_pr(number):
    click(wait_enabled(cid="pr_bottom_merge", timeout=40, label="Merge button"))
    click(wait_for(cid="pr_action_sheet_confirm", label="merge confirm"))
    wait_api(merged, number, label="merged")
    wait_for(contains="已合并", timeout=30, label="merged UI")


RESULTS = []


def scenario(name, fn):
    print(f"=== {name} ===")
    try:
        fn()
        RESULTS.append((name, "PASS"))
        print(f"PASS {name}")
    except SystemExit as err:
        RESULTS.append((name, f"FAIL: {err}"))
        print(f"FAIL {name}: {err}")


def s_merge_method(method):
    def run():
        policy(approval_required_reviewers_enable=False, approval_required_reviewers=0,
               approval_required_approvers=0, merge_method=method)
        number, title, _ = make_base_pr(f"method-{method}")
        restart_and_login(T1)
        open_all_prs()
        open_pr(title)
        merge_pr(number)
    return run


def s_ff_non_ff_blocked():
    policy(approval_required_reviewers_enable=False, approval_required_reviewers=0,
           approval_required_approvers=1, merge_method="ff")
    make_base_divergence("ff")
    number, title, _ = make_fork_pr("matrix-ff")
    restart_and_login(T1)
    open_all_prs()
    open_pr(title)
    approve_accepts(number)
    expect_merge_disabled("Merge button appeared despite a non-fast-forward head")
    _, detail = api(f"/repos/{BASE_REPO}/pulls/{number}", T1)
    gates = detail.get("mergeable_state") or {}
    if gates.get("non_ff_passed") is not False or gates.get("state") is True:
        raise SystemExit("unexpected non-ff gate state")


def s_reviewer_gate_blocks_merge():
    policy(approval_required_reviewers_enable=True, approval_required_reviewers=1,
           approval_required_approvers=0, merge_method="merge")
    number, title, _ = make_fork_pr("matrix-reviewer-gate", reviewers=APPROVER)
    restart_and_login(T1)
    open_all_prs()
    open_pr(title)
    approve_accepts(number)
    expect_merge_disabled("Merge button appeared despite the pending reviewer gate")
    _, detail = api(f"/repos/{BASE_REPO}/pulls/{number}", T1)
    gates = detail.get("mergeable_state") or {}
    if gates.get("approval_reviewers_required_passed") is not False or gates.get("state") is True:
        raise SystemExit("unexpected reviewer gate state")


def s_two_approvers_one_accept():
    policy(approval_required_reviewers_enable=False, approval_required_reviewers=0,
           approval_required_approvers=2, merge_method="merge")
    number, title, _ = make_fork_pr("matrix-two-approvers")
    restart_and_login(T1)
    open_all_prs()
    open_pr(title)
    approve_accepts(number)
    expect_merge_disabled("Merge button appeared with one of two approvers accepted")
    _, detail = api(f"/repos/{BASE_REPO}/pulls/{number}", T1)
    gates = detail.get("mergeable_state") or {}
    if gates.get("approval_approvers_required_passed") is not False or gates.get("state") is True:
        raise SystemExit("unexpected approver gate state")


def s_non_assignee_blocked():
    policy(approval_required_reviewers_enable=False, approval_required_reviewers=0,
           approval_required_approvers=1, merge_method="merge")
    number, title, _ = make_fork_pr("matrix-non-assignee", assignees=None)
    restart_and_login(T1)
    open_all_prs()
    open_pr(title)
    button = wait_for(cid="pr_bottom_approve", label="Approve button")
    click(button)
    if not absent("pr_action_sheet_confirm", seconds=2.5):
        raise SystemExit("Approve sheet opened for a non-assignee viewer")
    detail = pull_request_detail(number)
    if accepted(detail):
        raise SystemExit("server unexpectedly accepted a non-assignee approval")
    expect_merge_disabled("Merge button appeared while the approver gate is pending")


def s_author_blocked():
    policy(approval_required_reviewers_enable=False, approval_required_reviewers=0,
           approval_required_approvers=1, merge_method="merge")
    number, title, _ = make_fork_pr("matrix-author", assignees=APPROVER)
    restart_and_login(T2)
    open_all_prs()
    open_pr(title)
    button = wait_for(cid="pr_bottom_approve", label="Approve button")
    click(button)
    if not absent("pr_action_sheet_confirm", seconds=2.5):
        raise SystemExit("Approve sheet opened for the pull request author")
    detail = pull_request_detail(number)
    if accepted(detail, AUTHOR):
        raise SystemExit("server unexpectedly accepted an author approval")


def s_head_change_safety():
    policy(approval_required_reviewers_enable=False, approval_required_reviewers=0,
           approval_required_approvers=1, merge_method="merge")
    number, title, branch = make_fork_pr("matrix-head-change")
    _, before = api(f"/repos/{BASE_REPO}/pulls/{number}", T1)
    old_head = (before.get("head") or {}).get("sha")
    restart_and_login(T1)
    open_all_prs()
    open_pr(title)
    extra = base64.b64encode(f"head change {time.strftime('%FT%T')}\n".encode()).decode()
    api(f"/repos/{FORK_REPO}/contents/e2e/head-change-{number}.md", T2, "POST",
        {"message": "Change head after review", "content": extra, "branch": branch})
    deadline = time.time() + 40
    while time.time() < deadline:
        _, now = api(f"/repos/{BASE_REPO}/pulls/{number}", T1)
        if (now.get("head") or {}).get("sha") != old_head:
            break
        time.sleep(1.0)
    else:
        raise SystemExit("server head never changed")
    click(wait_for(cid="pr_bottom_approve", label="Approve button"))
    click(wait_for(cid="pr_action_sheet_confirm", label="approve confirm"))
    time.sleep(4)
    detail = pull_request_detail(number)
    if accepted(detail):
        raise SystemExit("server accepted approval for a stale head")
    found = False
    for _ in range(4):
        if find(comps(), contains="head 已变更") is not None:
            found = True
            break
        swipe_up()
    if not found:
        raise SystemExit("head mismatch message not shown")


def s_closed_safety():
    policy(approval_required_reviewers_enable=False, approval_required_reviewers=0,
           approval_required_approvers=1, merge_method="merge")
    number, title, _ = make_fork_pr("matrix-closed")
    restart_and_login(T1)
    open_all_prs()
    open_pr(title)
    code, body = api(f"/repos/{BASE_REPO}/pulls/{number}", T1, "PATCH", {"state": "closed"})
    if code != 200:
        raise SystemExit(f"could not close PR for the test: {code} {body}")
    click(wait_for(cid="pr_bottom_approve", label="Approve button"))
    click(wait_for(cid="pr_action_sheet_confirm", label="approve confirm"))
    wait_for(contains="只有开启中的 Pull Request 才能 Approve", timeout=30,
             label="closed-state block message")
    detail = pull_request_detail(number)
    if accepted(detail):
        raise SystemExit("server accepted approval for a closed pull request")


def s_draft_blocks_merge():
    policy(approval_required_reviewers_enable=False, approval_required_reviewers=0,
           approval_required_approvers=1, merge_method="merge")
    number, title, _ = make_fork_pr("matrix-draft", draft=True)
    _, detail = api(f"/repos/{BASE_REPO}/pulls/{number}", T1)
    if detail.get("draft") is not True:
        raise SystemExit("server did not create a draft pull request")
    restart_and_login(T1)
    open_all_prs()
    open_pr(title)
    approve_accepts(number)
    expect_merge_disabled("Merge button appeared for a draft pull request")
    _, detail = api(f"/repos/{BASE_REPO}/pulls/{number}", T1)
    gates = detail.get("mergeable_state") or {}
    if gates.get("work_in_progress_passed") is not False:
        raise SystemExit("unexpected draft gate state")


def s_tester_gate_blocks_merge():
    policy(approval_required_reviewers_enable=False, approval_required_reviewers=0,
           approval_required_approvers=0, approval_required_testers=1, merge_method="merge")
    number, title, _ = make_fork_pr("matrix-tester", assignees=None, testers=APPROVER)
    restart_and_login(T1)
    open_all_prs()
    open_pr(title)
    expect_merge_disabled("Merge button appeared while the tester gate is pending")
    _, detail = api(f"/repos/{BASE_REPO}/pulls/{number}", T1)
    gates = detail.get("mergeable_state") or {}
    if gates.get("approval_testers_required_passed") is not False:
        raise SystemExit("unexpected tester gate state")


def s_merge_by_self_disabled():
    policy(approval_required_reviewers_enable=False, approval_required_reviewers=0,
           approval_required_approvers=0, disable_merge_by_self=True, merge_method="merge")
    number, title, _ = make_base_pr("self-merge-disabled")
    restart_and_login(T1)
    open_all_prs()
    open_pr(title)
    expect_merge_disabled("Merge button appeared while self-merge is disabled")
    _, detail = api(f"/repos/{BASE_REPO}/pulls/{number}", T1)
    gates = detail.get("mergeable_state") or {}
    if gates.get("merge_by_self_passed") is not False:
        raise SystemExit("unexpected self-merge gate state")


if __name__ == "__main__":
    wanted = sys.argv[1] if len(sys.argv) > 1 else "all"
    scenarios = {
        "merge": ("merge-method-merge", s_merge_method("merge")),
        "ffmethod": ("merge-method-ff", s_merge_method("ff")),
        "rebase": ("merge-method-rebase_merge", s_merge_method("rebase_merge")),
        "ffblocked": ("ff-stale-branch-blocked", s_ff_non_ff_blocked),
        "reviewer": ("reviewer-gate-blocks-merge", s_reviewer_gate_blocks_merge),
        "two": ("two-approvers-one-accept", s_two_approvers_one_accept),
        "nonassignee": ("non-assignee-blocked", s_non_assignee_blocked),
        "author": ("author-blocked", s_author_blocked),
        "head": ("head-change-safety", s_head_change_safety),
        "closed": ("closed-safety", s_closed_safety),
        "draft": ("draft-blocks-merge", s_draft_blocks_merge),
        "tester": ("tester-gate-blocks-merge", s_tester_gate_blocks_merge),
        "selfmerge": ("merge-by-self-disabled", s_merge_by_self_disabled),
    }
    if wanted != "all" and wanted not in scenarios:
        print(f"unknown scenario: {wanted}")
        print("supported: all, " + ", ".join(scenarios))
        raise SystemExit(2)
    for key, (name, fn) in scenarios.items():
        if wanted in ("all", key):
            scenario(name, fn)
    print("\n=== summary ===")
    failed = False
    for name, result in RESULTS:
        print(f"{result:12} {name}")
        if not result.startswith("PASS"):
            failed = True
    if failed:
        raise SystemExit(1)
