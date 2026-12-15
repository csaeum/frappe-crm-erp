#!/usr/bin/env bash
# This file is part of frappe-crm-erp.
#
# (c) Christian Säum <Christian.Saeum@Web-SEO-Consulting.eu> - Web-SEO-Consulting.eu
#
# This source file is subject to the GNU Affero General Public License v3
# that is bundled with this source code in the file LICENSE.

# Builds the release notes (Markdown) for a release tag from the Conventional Commits
# since the previous release tag. Usage: release-notes.sh <tag>
set -euo pipefail

TAG="${1:?usage: release-notes.sh <tag>}"
PATTERN='v[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9]*'

# Previous release tag, if there is one (a tag has no predecessor on its first release)
PREV="$(git describe --tags --abbrev=0 --match "${PATTERN}" "${TAG}^" 2>/dev/null || true)"
RANGE="${TAG}"
[ -n "${PREV}" ] && RANGE="${PREV}..${TAG}"

SUBJECTS="$(git log --no-merges --format='%s' "${RANGE}" | grep -v -E '^chore: initial import' || true)"

# Turns "feat(scope): text" into "- **scope:** text" and "fix: text" into "- text"
format() {
  sed -E \
    -e 's/^[a-z]+\(([^)]+)\)!?: (.*)$/- **\1:** \2/' \
    -e 's/^[a-z]+!?: (.*)$/- \1/' \
    -e '/^- /!s/^/- /'
}

section() {
  local title="$1" lines="$2"
  [ -z "${lines}" ] && return 0
  printf '### %s\n\n%s\n\n' "${title}" "$(printf '%s\n' "${lines}" | format)"
}

FEAT="$(printf '%s\n' "${SUBJECTS}" | grep -E '^feat' || true)"
FIX="$(printf '%s\n' "${SUBJECTS}" | grep -E '^fix' || true)"
DEPS="$(printf '%s\n' "${SUBJECTS}" | grep -E '^(chore|build)\(deps' || true)"
REST="$(printf '%s\n' "${SUBJECTS}" | grep -v -E '^(feat|fix)' | grep -v -E '^(chore|build)\(deps' | grep -v '^$' || true)"

if [ -n "${PREV}" ]; then
  printf '## Änderungen seit %s\n\n' "${PREV}"
else
  printf '## Erster Release\n\nErster Release dieses Repos auf dem neuen Forgejo (Historie neu begonnen).\n\n'
fi

section 'Neu' "${FEAT}"
section 'Behoben' "${FIX}"
section 'Abhängigkeiten und Images' "${DEPS}"
section 'Weitere Änderungen' "${REST}"

if [ -n "${PREV}" ] && [ -z "${FEAT}${FIX}${DEPS}${REST}" ]; then
  printf 'Keine inhaltlichen Änderungen.\n\n'
fi

if [ -n "${PREV}" ] && [ -n "${GITHUB_SERVER_URL:-}" ] && [ -n "${GITHUB_REPOSITORY:-}" ]; then
  printf 'Alle Änderungen: %s/%s/compare/%s...%s\n' "${GITHUB_SERVER_URL}" "${GITHUB_REPOSITORY}" "${PREV}" "${TAG}"
fi
