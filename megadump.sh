#!/usr/bin/env bash
# One-command A1708/BCM4350 collection + GitHub upload.
# All outputs stay inside this repository. No local build or live-driver changes.
set -Eeuo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BRANCH="dev/bcm4350-investigation"
cd "$REPO"

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

command -v git >/dev/null 2>&1 || die "git is required"
[ -f "$REPO/.git/config" ] || die "This directory is not a Git checkout"
[ -x "$REPO/scripts/collect-a1708-megadump.sh" ] || die "Mega-dump collector missing"

CURRENT_BRANCH="$(git branch --show-current)"
[ "$CURRENT_BRANCH" = "$BRANCH" ] ||
    die "Expected branch $BRANCH, current branch is $CURRENT_BRANCH"

REMOTE="$(git remote get-url origin 2>/dev/null || true)"
case "$REMOTE" in
    https://github.com/negr666omg/bcm4350-fix.git|git@github.com:negr666omg/bcm4350-fix.git|https://github.com/negr666omg/bcm4350-fix)
        ;;
    *)
        die "origin does not point to negr666omg/bcm4350-fix: $REMOTE"
        ;;
esac

if [ -n "$(git status --porcelain --untracked-files=all)" ]; then
    git status --short
    die "Working tree is not clean. Commit/stash intentional edits before running."
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
ARCHIVE="$REPO/reports/a1708-megadump-$STAMP.tar.gz"

printf '=== Collecting read-only A1708 / BCM4350 mega-dump ===\n'
bash "$REPO/scripts/collect-a1708-megadump.sh" "$STAMP"
[ -s "$ARCHIVE" ] || die "Archive was not created: $ARCHIVE"

printf '\n=== Publishing sanitized archive to GitHub ===\n'
git add -f -- "$ARCHIVE"
git commit -m "Add sanitized A1708 diagnostics $STAMP"
git push origin "$BRANCH"

printf '\nPublished: reports/a1708-megadump-%s.tar.gz\n' "$STAMP"
printf 'GitHub: https://github.com/negr666omg/bcm4350-fix/tree/%s/reports\n' "$BRANCH"
