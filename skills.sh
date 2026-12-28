#!/usr/bin/env bash
# Installs the Claude Code skills in skills/ for the current user, so they work in every
# project on this machine. Run again after git pull to update them.
#   ./skills.sh        install or update
#   ./skills.sh --off  remove them
set -euo pipefail

die() { printf '\nLỗi: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "Chạy bằng user dùng Claude Code, không dùng root hay sudo."
src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/skills"
dest="$HOME/.claude/skills"
case "${1:-}" in ""|--off) ;; *) die "Không hiểu tùy chọn: $1" ;; esac
command -v python3 >/dev/null && command -v git >/dev/null || die "Cần có python3 và git."

for skill in "$src"/*/; do
  name="$(basename "$skill")"
  # Someone else's skill of the same name is left alone.
  if [ -e "$dest/$name" ] && [ ! -e "$dest/$name/.skylite" ]; then
    die "Đã có skill khác tên $name trong $dest. Đổi tên nó rồi chạy lại."
  fi
  rm -rf "${dest:?}/$name"
  if [ "${1:-}" = --off ]; then
    echo "Đã gỡ /$name"
  else
    mkdir -p "$dest"
    cp -R "$skill" "$dest/$name"
    touch "$dest/$name/.skylite"
    echo "Đã cài /$name"
  fi
done
