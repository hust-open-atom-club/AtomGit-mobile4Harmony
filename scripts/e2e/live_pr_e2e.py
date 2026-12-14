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


def hdc(*args: str) -> str:
    out = subprocess.run([HDC, *args], capture_output=True, text=True, timeout=60)
    return out.stdout


def api(path: str, token: str) -> dict:
    req = urllib.request.Request(API + path)
    req.add_header("Authorization", "Bearer " + token)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode() or "{}")


def dump() -> dict:
    hdc("shell", "uitest", "dumpLayout", "-p", "/data/local/tmp/e2e-live.json")
    hdc("file", "recv", "/data/local/tmp/e2e-live.json", "/tmp/e2e-live.json")
    with open("/tmp/e2e-live.json") as f:
        return json.load(f)


def flatten(node: dict, out: list) -> list:
    attrs = node.get("attributes", {})
    match = re.match(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", attrs.get("bounds", ""))
    if match:
        x1, y1, x2, y2 = map(int, match.groups())
        out.append({
            "type": attrs.get("type", ""),
            "id": attrs.get("id", ""),
            "text": attrs.get("text", ""),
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


def login_if_needed(token: str) -> None:
    comps = components()
    if find(comps, cid="login_token_input") is None:
        print("already logged in")
        return
    print("logging in")
    click(find(comps, cid="login_token_input"))
    hdc("shell", "uitest", "uiInput", "text", token)
    hdc("shell", "uitest", "uiInput", "keyEvent", "Back")
    wait_for(cid="login_submit", label="login submit")
    click(find(components(), cid="login_submit"))
    wait_for(cid="tab_todo", timeout=40, label="tab bar")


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


def run(number: int, title: str, token: str) -> None:
    login_if_needed(token)
    open_worklist()
    select_to_approve()
    row = wait_for(contains=title, timeout=30, label="PR row")
    print(f"open PR #{number}")
    click(row)
    wait_for(cid="pr_state_chip", timeout=30, label="detail header")
    approve = wait_for(cid="pr_bottom_approve", timeout=20, label="Approve button")
    print("tap Approve")
    click(approve)
    click(wait_for(cid="pr_action_sheet_confirm", timeout=10, label="sheet confirm"))
    wait_api(accepted, token, number, label="assignee accept=true")
    print("wait Merge button")
    merge = wait_for(cid="pr_bottom_merge", timeout=40, label="Merge button")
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
