#!/usr/bin/env bash
# Ein Einstieg für Prüfung und Release, gemeinsame Schritte aus tool/werkbank.
#
#   tool/release.sh verify             Ordner prüfen, dann tool/check.sh (Tests und Builds)
#   tool/release.sh push [args]        git push, geprüften Commit auf GitHub vermerken
#   tool/release.sh changelog [--draft] | notes [--draft]
#   tool/release.sh archive <Schema> <ios|macos|tvos> [--upload]   Store-Archiv, Build-Nummer = Commits
#   tool/release.sh version | upload-apple <xcarchive>
#   tool/release.sh asc [build] | asc --pull   Store-Texte abgleichen (STANDARD.md)
set -euo pipefail
# shellcheck source-path=SCRIPTDIR
# shellcheck source=werkbank/lib/common.sh
. "$(dirname "$0")/werkbank/lib/common.sh"
wb_enter_repo
wb_load_conf

case "${1:-}" in
  verify) wb_verify "${2:-}" ;;
  push) shift; wb_push "$@" ;;
  layout) wb_layout ;;
  changelog) shift; wb_changelog "$@" ;;
  notes) shift; wb_store_notes "$@" ;;
  version) shift; wb_version "$@" ;;
  archive) shift; wb_archive "$@" ;;
  upload-apple) shift; wb_upload_apple "$@" ;;
  asc) shift; wb_asc "$@" ;;
  *) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
