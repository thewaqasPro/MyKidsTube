#!/usr/bin/env python3
"""MyKidsTube GitHub Release Script.

Automates version bumping (version.json, pubspec.yaml, fallback version),
pre-flight checks (Flutter analyze/test + Portal typecheck/build),
split-ABI Android APK builds, git commit/tag/push, and GitHub Release publishing.

Usage:
  python3 scripts/release.py 1.5.0
  python3 scripts/release.py 1.5.0 --title "Action Center & Optional Multi-Profiles"
  python3 scripts/release.py 1.5.0 --notes "- Action Center on video & shorts players\\n- Optional multi-kid profiles"
  python3 scripts/release.py 1.5.0 --dry-run
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

REPO_OWNER = "thewaqasPro"
REPO_NAME = "MyKidsTube"
ROOT_DIR = Path(__file__).resolve().parent.parent
MOBILE_DIR = ROOT_DIR / "apps" / "mobile"
PORTAL_DIR = ROOT_DIR / "apps" / "portal"
VERSION_JSON = ROOT_DIR / "version.json"
PUBSPEC_YAML = MOBILE_DIR / "pubspec.yaml"
DASHBOARD_DART = MOBILE_DIR / "lib" / "screens" / "parent_dashboard_screen.dart"
APK_OUT_DIR = MOBILE_DIR / "build" / "app" / "outputs" / "flutter-apk"


def build_env() -> dict[str, str]:
    env = os.environ.copy()
    brew_node = "/opt/homebrew/opt/node/bin"
    if os.path.isdir(brew_node):
        env["PATH"] = f"{brew_node}:/opt/homebrew/bin:{env.get('PATH', '')}"
    return env


def run(cmd: list[str], cwd: Path = ROOT_DIR, capture: bool = False) -> subprocess.CompletedProcess[str]:
    print(f"==> Running: {' '.join(cmd)}")
    return subprocess.run(
        cmd,
        cwd=str(cwd),
        env=build_env(),
        check=True,
        text=True,
        capture_output=capture,
    )


def get_last_tag() -> str:
    res = subprocess.run(
        ["git", "tag", "--sort=-v:refname"],
        cwd=str(ROOT_DIR),
        text=True,
        capture_output=True,
    )
    tags = [line.strip() for line in res.stdout.splitlines() if line.strip()]
    return tags[0] if tags else ""


def auto_release_notes(last_tag: str) -> str:
    log_range = f"{last_tag}..HEAD" if last_tag else "-n 10"
    cmd = ["git", "log", "--pretty=format:- %s", "--no-merges"]
    if last_tag:
        cmd.append(log_range)
    else:
        cmd.extend(["-n", "10"])
    res = subprocess.run(cmd, cwd=str(ROOT_DIR), text=True, capture_output=True)
    lines = [line for line in res.stdout.splitlines() if line.strip()][:20]
    return "\n".join(lines) if lines else "- General improvements, fixes, and stability updates."


def bump_versions(version: str, version_code: int, title: str, notes: str, apk_url: str, page_url: str) -> None:
    VERSION_JSON.write_text(
        json.dumps(
            {
                "version": version,
                "versionCode": version_code,
                "releaseTitle": title,
                "releaseNotes": notes,
                "apkDownloadUrl": apk_url,
                "downloadPageUrl": page_url,
            },
            indent=2,
            ensure_ascii=False,
        )
        + "\n",
        encoding="utf-8",
    )

    pubspec_text = PUBSPEC_YAML.read_text(encoding="utf-8")
    new_pubspec, count = re.subn(
        r"^version:\s+.*$",
        f"version: {version}+{version_code}",
        pubspec_text,
        count=1,
        flags=re.MULTILINE,
    )
    if count != 1:
        sys.exit("ERROR: Failed to update version in apps/mobile/pubspec.yaml")
    PUBSPEC_YAML.write_text(new_pubspec, encoding="utf-8")

    if DASHBOARD_DART.exists():
        dash_text = DASHBOARD_DART.read_text(encoding="utf-8")
        new_dash, _ = re.subn(
            r"String _appVersion = '[^']+';",
            f"String _appVersion = '{version}';",
            dash_text,
            count=1,
        )
        DASHBOARD_DART.write_text(new_dash, encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description="Launch a new MyKidsTube version on GitHub.")
    parser.add_argument("version", help="Semantic version, e.g. 1.5.0")
    parser.add_argument("version_code", nargs="?", type=int, help="Android versionCode (auto-increments if omitted)")
    parser.add_argument("--title", default="", help="Release title suffix (prefixed with 'MyKidsTube vX.Y.Z — ')")
    parser.add_argument("--notes", default="", help="Release notes markdown (auto-generated from git log if omitted)")
    parser.add_argument("--skip-tests", action="store_true", help="Skip Flutter and Portal checks")
    parser.add_argument("--skip-apk", action="store_true", help="Skip building Android release APKs")
    parser.add_argument("--dry-run", action="store_true", help="Preview plan without modifying files or pushing")
    args = parser.parse_args()

    version = args.version.lstrip("v")
    if not re.match(r"^\d+\.\d+\.\d+$", version):
        sys.exit(f"ERROR: Version must be semantic (e.g. 1.5.0), got: {version}")

    current_meta = json.loads(VERSION_JSON.read_text(encoding="utf-8"))
    if args.version_code is not None:
        version_code = args.version_code
    elif current_meta.get("version") == version:
        version_code = int(current_meta["versionCode"])
    else:
        version_code = int(current_meta["versionCode"]) + 1
    tag = f"v{version}"
    last_tag = get_last_tag()

    existing = subprocess.run(["git", "rev-parse", tag], cwd=str(ROOT_DIR), capture_output=True)
    if existing.returncode == 0:
        sys.exit(f"ERROR: Git tag {tag} already exists locally.")

    release_title = f"MyKidsTube {tag} — {args.title}" if args.title else f"MyKidsTube {tag}"
    release_notes = args.notes.replace("\\n", "\n") if args.notes else auto_release_notes(last_tag)
    apk_url = f"https://github.com/{REPO_OWNER}/{REPO_NAME}/releases/download/{tag}/app-arm64-v8a-release.apk"
    page_url = f"https://github.com/{REPO_OWNER}/{REPO_NAME}/releases/latest"

    print("-" * 60)
    print("MyKidsTube Release Plan")
    print("-" * 60)
    print(f"Version:    {version} (+{version_code})")
    print(f"Git Tag:    {tag} (previous: {last_tag or 'none'})")
    print(f"Title:      {release_title}")
    print(f"APK URL:    {apk_url}")
    print(f"Skip Tests: {args.skip_tests} | Skip APK: {args.skip_apk} | Dry Run: {args.dry_run}")
    print("-" * 60)
    print(release_notes)
    print("-" * 60)

    if args.dry_run:
        print("==> Dry run enabled — no files modified, no build or push executed.")
        return

    if not args.skip_tests:
        run(["flutter", "analyze", "--no-fatal-infos"], cwd=MOBILE_DIR)
        run(["flutter", "test"], cwd=MOBILE_DIR)
        run(["pnpm", "typecheck"], cwd=PORTAL_DIR)
        run(["pnpm", "build"], cwd=PORTAL_DIR)

    print("==> Updating version.json, apps/mobile/pubspec.yaml, and fallback version...")
    bump_versions(version, version_code, release_title, release_notes, apk_url, page_url)

    apk_files: list[str] = []
    if not args.skip_apk:
        stale_universal = APK_OUT_DIR / "app-release.apk"
        if stale_universal.exists():
            print(f"==> Removing stale universal APK: {stale_universal.name}")
            stale_universal.unlink()
        run(["flutter", "build", "apk", "--release", "--split-per-abi"], cwd=MOBILE_DIR)
        apk_files = sorted(glob.glob(str(APK_OUT_DIR / "app-*-release.apk")))
        if not apk_files:
            sys.exit(f"ERROR: No release APKs found in {APK_OUT_DIR}")

    branch = run(["git", "rev-parse", "--abbrev-ref", "HEAD"], capture=True).stdout.strip()
    run(["git", "add", "-A"])
    diff_check = subprocess.run(["git", "diff", "--cached", "--quiet"], cwd=str(ROOT_DIR))
    if diff_check.returncode != 0:
        run(["git", "commit", "-m", f"chore(release): release {tag} (+{version_code})"])

    run(["git", "tag", "-a", tag, "-m", release_title])
    run(["git", "push", "origin", branch])
    run(["git", "push", "origin", tag])

    gh_path = shutil.which("gh")
    gh_authed = False
    if gh_path:
        gh_authed = subprocess.run([gh_path, "auth", "status"], capture_output=True).returncode == 0

    if gh_path and gh_authed:
        cmd = [gh_path, "release", "create", tag, *apk_files, "--title", release_title, "--notes", release_notes]
        run(cmd)
        print(f"==> Release published: https://github.com/{REPO_OWNER}/{REPO_NAME}/releases/tag/{tag}")
    else:
        print("\n" + "=" * 60)
        print(f"Tag {tag} pushed to GitHub!")
        print("=" * 60)
        print("Install & authenticate GitHub CLI for 1-command publishing next time:")
        print("  brew install gh && gh auth login")
        print(f"  gh release create {tag} {' '.join(apk_files)} --title \"{release_title}\" --notes \"{release_notes}\"")
        print("\nOr finish publishing in your browser:")
        print(f"  https://github.com/{REPO_OWNER}/{REPO_NAME}/releases/new?tag={tag}")
        for apk in apk_files:
            print(f"  Attach APK: {apk}")
        print("=" * 60)


if __name__ == "__main__":
    main()
