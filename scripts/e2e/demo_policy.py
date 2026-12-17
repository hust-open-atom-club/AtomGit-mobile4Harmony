#!/usr/bin/env python3
"""Switch the test-repo approval policy between demo scenarios.

Usage:
    python3 scripts/e2e/demo_policy.py approver1
    python3 scripts/e2e/demo_policy.py reviewer1
    python3 scripts/e2e/demo_policy.py approvers2
    python3 scripts/e2e/demo_policy.py tester1
    python3 scripts/e2e/demo_policy.py ff
"""
import json
import subprocess
import sys
import urllib.request

API = "https://api.atomgit.com/api/v5"
REPO = "Rourou2285/atomgit-mobile4harmony-test"
PAT = subprocess.run(
    ["security", "find-generic-password", "-s", "atomgit-mobile-e2e-pat", "-w"],
    capture_output=True, text=True, check=True).stdout.strip()

MODES = {
    "approver1": {
        "approval_required_reviewers_enable": False,
        "approval_required_reviewers": 0,
        "approval_required_approvers": 1,
        "approval_required_testers": 0,
        "merge_method": "merge",
    },
    "reviewer1": {
        "approval_required_reviewers_enable": True,
        "approval_required_reviewers": 1,
        "approval_required_approvers": 0,
        "approval_required_testers": 0,
        "merge_method": "merge",
    },
    "approvers2": {
        "approval_required_reviewers_enable": False,
        "approval_required_reviewers": 0,
        "approval_required_approvers": 2,
        "approval_required_testers": 0,
        "merge_method": "merge",
    },
    "tester1": {
        "approval_required_reviewers_enable": False,
        "approval_required_reviewers": 0,
        "approval_required_approvers": 0,
        "approval_required_testers": 1,
        "merge_method": "merge",
    },
    "ff": {
        "approval_required_reviewers_enable": False,
        "approval_required_reviewers": 0,
        "approval_required_approvers": 1,
        "approval_required_testers": 0,
        "merge_method": "ff",
    },
    "approvers0": {
        "approval_required_reviewers_enable": False,
        "approval_required_reviewers": 0,
        "approval_required_approvers": 0,
        "approval_required_testers": 0,
        "merge_method": "merge",
    },
}


def main() -> None:
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    if mode not in MODES:
        print("modes:", ", ".join(MODES))
        raise SystemExit(2)
    req = urllib.request.Request(
        API + f"/repos/{REPO}/pull_request_settings",
        data=json.dumps(MODES[mode]).encode(), method="PUT")
    req.add_header("Authorization", "Bearer " + PAT)
    req.add_header("Content-Type", "application/json")
    with urllib.request.urlopen(req, timeout=30) as resp:
        body = json.loads(resp.read().decode())
    m = body.get("merge_request_setting", {})
    print(f"policy={mode} reviewers={m.get('approval_required_reviewers')} "
          f"approvers={m.get('approval_required_approvers')} "
          f"testers={m.get('approval_required_testers')} "
          f"merge_method={body.get('merge_method')}")


if __name__ == "__main__":
    main()
