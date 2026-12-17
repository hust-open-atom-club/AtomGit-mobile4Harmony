#!/usr/bin/env python3
"""Live end-to-end driver for the AtomGit mobile approve/merge flow.

The script drives the production HAP on the local HarmonyOS emulator through
`hdc` + `uitest`, against real AtomGit data. The PAT is read from the macOS
keychain at runtime and is never written to disk or printed.

Prerequisites:
- DevEco Studio installation with the bundled hdc (see the constants below).
- The `Pura 90` emulator started, production HAP installed and the test repo
  policy set to require approvers (not reviewers; reviewer approval is web-only
  and cannot be automated through the public API).
- An open pull request authored by the second identity with the first identity
  as an assignee whose `accept` is false.

Usage:
    python3 scripts/e2e/live_pr_e2e.py <number> <title>
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.request

HDC = os.environ.get(
    "HDC", "/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc")
API = "https://api.atomgit.com/api/v5"
REPO = os.environ.get("ATOMGIT_E2E_REPO", "Rourou2285/atomgit-mobile4harmony-test")
PAT_SERVICE = os.environ.get("ATOMGIT_E2E_PAT_SERVICE", "atomgit-mobile-e2e-pat")
APPROVER_LOGIN = os.environ.get("ATOMGIT_E2E_APPROVER", "Rourou2285")


def keychain(service: str) -> str:
    out = subprocess.run(["security", "find-generic-password", "-s", service, "-w"],
                         capture_output=True, text=True, check=True)
    return out.stdout.strip()


def hdc_result(*args: str) -> subprocess.CompletedProcess:
    try:
        result = subprocess.run([HDC, *args], capture_output=True, text=True, timeout=60)
    except subprocess.TimeoutExpired:
        raise SystemExit("hdc command timed out") from None
    if result.returncode != 0:
        raise SystemExit(f"hdc command failed (exit {result.returncode})")
    return result


def hdc(*args: str) -> str:
    return hdc_result(*args).stdout


def api(path: str, token: str) -> dict:
    req = urllib.request.Request(API + path)
    req.add_header("Authorization", "Bearer " + token)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode() or "{}")


REMOTE_DUMP = "/data/local/tmp/e2e-live.json"
LOCAL_DUMP = "/tmp/e2e-live.json"


def dump() -> dict:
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
        with open(LOCAL_DUMP) as f:
            return json.load(f)
    except (OSError, ValueError):
        raise SystemExit("layout dump unreadable") from None


def flatten(node: dict, out: list) -> list:
    attrs = node.get("attributes", {})
    match = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", attrs.get("bounds", ""))
    if match:
        x1, y1, x2, y2 = map(int, match.groups())
        out.append({
            "type": attrs.get("type", ""),
            "id": attrs.get("id", ""),
            "text": attrs.get("text", ""),
            "enabled": attrs.get("enabled", ""),
            "center": ((x1 + x2) // 2, (y1 + y2) // 2),
        })
    for child in node.get("children", []):
        flatten(child, out)
    return out


def components() -> list:
    return flatten(dump(), [])


def find(comps: list, cid: str | None = None, text: str | None = None,
         contains: str | None = None):
    for comp in comps:
        if cid is not None and comp["id"] != cid:
            continue
        if text is not None and comp["text"] != text:
            continue
        if contains is not None and contains not in comp["text"]:
            continue
        return comp
    return None


def click(comp: dict) -> None:
    hdc("shell", "uitest", "uiInput", "click",
        str(comp["center"][0]), str(comp["center"][1]))


def wait_for(cid: str | None = None, text: str | None = None,
             contains: str | None = None, timeout: float = 20.0,
             label: str = "") -> dict:
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        comps = components()
        hit = find(comps, cid=cid, text=text, contains=contains)
        if hit is not None:
            print(f"  found {label or cid or text or contains}")
            return hit
        last = comps
        time.sleep(0.6)
    print(f"  TIMEOUT waiting for {label or cid or text or contains}")
    for comp in (last or [])[:40]:
        print("   ", comp["type"], comp["id"], repr(comp["text"]), comp["center"])
    raise SystemExit(1)


def wait_enabled(cid: str, timeout: float = 30.0, label: str = "") -> dict:
    deadline = time.time() + timeout
    while time.time() < deadline:
        hit = find(components(), cid=cid)
        if hit is not None and hit.get("enabled") == "true":
            return hit
        time.sleep(0.6)
    print(f"  TIMEOUT waiting for {label or cid} to become enabled")
    raise SystemExit(1)


def wait_api(pred, token: str, number: int, timeout: float = 40.0,
             label: str = "") -> dict:
    deadline = time.time() + timeout
    detail = {}
    while time.time() < deadline:
        detail = api(f"/repos/{REPO}/pulls/{number}", token)
        if pred(detail):
            print(f"  API confirmed: {label}")
            return detail
        time.sleep(1.0)
    print(f"  API TIMEOUT: {label}")
    raise SystemExit(1)


def accepted(detail: dict) -> bool:
    return any(item.get("login") == APPROVER_LOGIN and item.get("accept") is True
               for item in detail.get("assignees") or [])


def merged(detail: dict) -> bool:
    return detail.get("merged") is True or (detail.get("state") or "").lower() == "merged"


def wait_for_any(cids: list, timeout: float = 40.0, label: str = "") -> dict:
    deadline = time.time() + timeout
    while time.time() < deadline:
        comps = components()
        for cid in cids:
            hit = find(comps, cid=cid)
            if hit is not None:
                return hit
        time.sleep(0.6)
    print(f"  TIMEOUT: {label or cids}")
    raise SystemExit(1)


def swipe_up() -> None:
    hdc("shell", "uitest", "uiInput", "swipe", "660", "1700", "660", "600", "300")
    time.sleep(0.8)


def scroll_wait(cid: str, timeout: float = 30.0, label: str = "") -> dict:
    deadline = time.time() + timeout
    while time.time() < deadline:
        hit = find(components(), cid=cid)
        if hit is not None:
            return hit
        swipe_up()
    print(f"  TIMEOUT scrolling to {label or cid}")
    raise SystemExit(1)


def login_with_token(token: str) -> None:
    print("logging in")
    click(wait_for(cid="login_token_input", label="token input"))
    hdc("shell", "uitest", "uiInput", "text", token)
    hdc("shell", "uitest", "uiInput", "keyEvent", "Back")
    click(wait_for(cid="login_submit", label="login submit"))
    wait_for(cid="tab_todo", timeout=40, label="tab bar")


def active_login() -> str:
    click(wait_for(cid="tab_mine", label="tab_mine"))
    return wait_for(cid="mine_login", timeout=20, label="mine login")["text"].lstrip("@")


def logout_current() -> None:
    click(wait_for(cid="tab_mine", label="tab_mine"))
    click(scroll_wait(cid="mine_logout", label="mine logout"))
    wait_for(cid="login_token_input", timeout=20, label="login input")


def verify_active_login() -> None:
    current = active_login()
    if current != APPROVER_LOGIN:
        raise SystemExit(f"expected active login {APPROVER_LOGIN}, got {current or '(empty)'}")
    print(f"active login confirmed: {current}")


def recover_root() -> None:
    for _ in range(6):
        comps = components()
        if find(comps, cid="login_token_input") is not None or find(comps, cid="tab_todo") is not None:
            return
        hdc("shell", "uitest", "uiInput", "keyEvent", "Back")
        time.sleep(1.0)
    hdc("shell", "aa", "force-stop", "com.atomgit.mobile")
    hdc("shell", "aa", "start", "-b", "com.atomgit.mobile", "-a", "EntryAbility")
    time.sleep(3)


def login_if_needed(token: str) -> None:
    recover_root()
    entry = wait_for_any(["login_token_input", "tab_todo"], timeout=40,
                         label="login or tab bar")
    if entry["id"] == "tab_todo":
        current = active_login()
        if current == APPROVER_LOGIN:
            print(f"already logged in as {current}")
            return
        print(f"switching account {current or '(empty)'} -> {APPROVER_LOGIN}")
        logout_current()
    login_with_token(token)
    verify_active_login()


def ensure_tab_bar() -> None:
    for _ in range(5):
        if find(components(), cid="tab_todo") is not None:
            return
        hdc("shell", "uitest", "uiInput", "keyEvent", "Back")
        time.sleep(1.0)
    wait_for(cid="tab_todo", timeout=10, label="tab bar")


def open_worklist() -> None:
    ensure_tab_bar()
    print("open Todo tab")
    click(wait_for(cid="tab_todo", timeout=15, label="tab_todo"))
    print("open Pull Requests worklist")
    click(wait_for(cid="todo_open_pull_requests", timeout=15, label="todo entry"))
    wait_for(cid="todo_worklist_page_pull_requests", timeout=20, label="PR worklist")


def select_to_approve() -> None:
    comps = components()
    if find(comps, cid="todo_filter_menu") is None:
        print("filter menu id not exposed; using the All list")
        return
    print("filter: To approve")
    click(find(comps, cid="todo_filter_menu"))
    click(wait_for(cid="todo_filter_to_approve", timeout=10, label="filter option"))
    click(wait_for(cid="todo_filter_done", timeout=10, label="filter done"))


def open_target_pr(number: int, title: str) -> None:
    row_id = f"todo_row_pull_request_{REPO}#{number}"
    for attempt in range(16):
        items = components()
        hit = find(items, cid=row_id)
        if hit is None:
            hit = find(items, text=title)
        if hit is not None and hit["center"][1] <= 2350:
            click(hit)
            break
        more = next((c for c in items if c["id"].startswith("todo_worklist_load_more")), None)
        if more is not None and more["center"][1] <= 2350:
            click(more)
            time.sleep(2.0)
        elif attempt == 0:
            time.sleep(4)
        else:
            swipe_up()
    else:
        raise SystemExit(f"row not found: #{number} {title}")
    wait_for(cid="pr_state_chip", timeout=30, label="detail header")
    expected = f"Pull Request #{number}"
    deadline = time.time() + 15
    while time.time() < deadline:
        comps = components()
        if find(comps, cid="pr_title", text=expected) is not None \
                or find(comps, text=expected) is not None:
            print(f"  verified detail title: {expected}")
            return
        time.sleep(0.6)
    raise SystemExit(f"opened the wrong pull request, expected {expected}")


def run(number: int, title: str, token: str) -> None:
    login_if_needed(token)
    open_worklist()
    select_to_approve()
    print(f"open PR #{number}")
    open_target_pr(number, title)
    approve = wait_for(cid="pr_bottom_approve", timeout=20, label="Approve button")
    print("tap Approve")
    click(approve)
    click(wait_for(cid="pr_action_sheet_confirm", timeout=10, label="sheet confirm"))
    wait_api(accepted, token, number, label="assignee accept=true")
    print("wait Merge button")
    merge = wait_enabled(cid="pr_bottom_merge", timeout=40, label="Merge button")
    print("tap Merge")
    click(merge)
    click(wait_for(cid="pr_action_sheet_confirm", timeout=10, label="merge confirm"))
    wait_api(merged, token, number, label="merged")
    wait_for(contains="已合并", timeout=30, label="merged UI state")
    print(f"ROUND OK: PR #{number} approved and merged")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__)
        raise SystemExit(2)
    run(int(sys.argv[1]), sys.argv[2], keychain(PAT_SERVICE))
