#!/usr/bin/env bash
# Starts Claude Code with Remote Control whenever the desktop starts, in a terminal
# window on the desktop, so it can be used from claude.ai/code or the Claude app.
#   ./claude-rc.sh [--dir DIR] [--name NAME]   set up, and start it now
#   ./claude-rc.sh --off                       stop it and remove the setup
# Claude Code documents no way to run this as a service, so it runs in tmux and is
# started again whenever it exits.
set -euo pipefail

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nLỗi: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "Chạy bằng user đã cài desktop, không dùng root hay sudo."

runner="$HOME/.local/bin/skylite-claude-rc"
window="$HOME/.local/bin/skylite-claude-rc-window"
autostart="$HOME/.config/autostart/skylite-claude-rc.desktop"
session=claude

if [ "${1:-}" = --off ]; then
  rm -f "$autostart" "$runner" "$window"
  tmux kill-session -t "$session" 2>/dev/null || true
  echo "Đã tắt. Desktop khởi động lần sau sẽ không mở Claude nữa."
  exit 0
fi

dir="$HOME/work" name="$(hostname)"
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) [ $# -ge 2 ] || die "--dir cần một thư mục."; dir="$2"; shift 2 ;;
    --name) [ $# -ge 2 ] || die "--name cần một tên."; name="$2"; shift 2 ;;
    *) die "Không hiểu tùy chọn: $1" ;;
  esac
done
dir="$(realpath -m "$dir")"
[ "$dir" != "$HOME" ] || die "Đừng dùng thư mục home: Claude Code không lưu lựa chọn tin cậy cho nó. Chọn thư mục con."

claude="$(command -v claude || true)"
[ -n "$claude" ] || claude="$HOME/.local/bin/claude"
[ -x "$claude" ] || die "Chưa có Claude Code. Cài trước: ./apps.sh claude"

if ! command -v tmux >/dev/null; then
  say "Cài tmux"
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq tmux >/dev/null
fi

say "Thư mục làm việc: $dir"
mkdir -p "$dir" "$(dirname "$runner")" "$(dirname "$autostart")"

# The runner keeps Remote Control up. When it ends quickly, the usual reason is a
# missing login, so it offers one; the first run also asks to enable and trust.
cat > "$runner" <<EOF
#!/usr/bin/env bash
cd $(printf '%q' "$dir") || exit 1
while true; do
  started=\$SECONDS
  $(printf '%q' "$claude") remote-control --name $(printf '%q' "$name")
  if [ \$((SECONDS - started)) -lt 30 ]; then
    echo
    echo "Remote Control dừng ngay. Nếu chưa đăng nhập: nhấn Enter, gõ /login, đăng nhập, rồi /exit."
    echo "Không nhấn gì thì 60 giây nữa tự thử lại."
    if read -r -t 60; then $(printf '%q' "$claude"); fi
  else
    echo "Remote Control đã dừng, chạy lại sau 10 giây..."
    sleep 10
  fi
done
EOF
chmod +x "$runner"

# Opens the window in the desktop's own terminal, XFCE or KDE Plasma.
cat > "$window" <<EOF
#!/bin/sh
if [ "\$XDG_CURRENT_DESKTOP" = KDE ] && command -v konsole >/dev/null; then
  exec konsole -p tabtitle="Claude Remote Control" -e tmux new-session -A -s $session $(printf '%q' "$runner")
fi
exec xfce4-terminal --title "Claude Remote Control" -x tmux new-session -A -s $session $(printf '%q' "$runner")
EOF
chmod +x "$window"

cat > "$autostart" <<EOF
[Desktop Entry]
Type=Application
Name=Claude Remote Control
Exec=$window
EOF

# Start it now in the running desktop, whose display a shell over SSH does not know.
if tmux has-session -t "$session" 2>/dev/null; then
  echo "Đang chạy rồi. Xem: tmux attach -t $session"
elif pid="$(pgrep -o -u "$(id -u)" -x xfce4-session || pgrep -o -u "$(id -u)" -x plasmashell)"; then
  while IFS= read -r -d '' var; do
    case "$var" in DISPLAY=*|XAUTHORITY=*|DBUS_*|XDG_*|QT_*|KDE_*) export "${var?}" ;; esac
  done < "/proc/$pid/environ"
  setsid "$window" >/dev/null 2>&1 < /dev/null &
  echo "Đã mở cửa sổ \"Claude Remote Control\" trên desktop."
else
  echo "Desktop chưa chạy. Cửa sổ sẽ tự mở khi desktop khởi động."
fi

echo
echo "Lần đầu: trong cửa sổ đó, trả lời y cho \"Enable Remote Control?\" và \"Trust $dir?\"."
echo "Nếu chưa đăng nhập, nó sẽ hướng dẫn. Sau đó mở claude.ai/code hoặc tab Code trong app Claude, chọn \"$name\"."
echo "Xem qua SSH: tmux attach -t $session (thoát ra mà không dừng: Ctrl+B rồi D). Tắt: ./claude-rc.sh --off"
