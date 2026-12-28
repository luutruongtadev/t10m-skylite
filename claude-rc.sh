#!/usr/bin/env bash
# Keeps Claude Code running with Remote Control, so it can be used from claude.ai/code
# or the Claude app. Starts with the desktop, in a window there, or with --service at
# boot through systemd, with no desktop needed.
#   ./claude-rc.sh [--service] [--dir DIR] [--name NAME]   set up, and start it now
#   ./claude-rc.sh --off                                   stop it and remove the setup
# It runs in tmux, for the login and first questions, and is started again whenever it
# exits. Only one of the two ways is set up at a time.
set -euo pipefail

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nLỗi: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "Chạy bằng user thường, không dùng root hay sudo."

runner="$HOME/.local/bin/skylite-claude-rc"
window="$HOME/.local/bin/skylite-claude-rc-window"
autostart="$HOME/.config/autostart/skylite-claude-rc.desktop"
session=claude
unit=skylite-claude-rc.service
unit_file="$HOME/.config/systemd/user/$unit"
unit_src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/systemd/$unit"

# A terminal on the desktop has the session's own bus, which has no systemd on it.
userctl() {
  local run
  run="/run/user/$(id -u)"
  XDG_RUNTIME_DIR="$run" DBUS_SESSION_BUS_ADDRESS="unix:path=$run/bus" systemctl --user "$@"
}
remove_desktop() {
  rm -f "$autostart" "$window"
  tmux kill-session -t "=$session" 2>/dev/null || true
}
remove_service() {
  [ -e "$unit_file" ] || return 0
  userctl disable --now --quiet "$unit" || die "Không tắt được dịch vụ $unit."
  rm -f "$unit_file"
  userctl daemon-reload
}

if [ "${1:-}" = --off ]; then
  remove_service
  remove_desktop
  rm -f "$runner"
  echo "Đã tắt. Claude sẽ không tự chạy nữa."
  exit 0
fi

dir="$HOME/work" name="$(hostname)" service=0
while [ $# -gt 0 ]; do
  case "$1" in
    --service) service=1; shift ;;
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

if [ "$service" = 1 ]; then
  [ -d /run/systemd/system ] || die "Máy này không chạy systemd."
fi

say "Thư mục làm việc: $dir"
mkdir -p "$dir" "$(dirname "$runner")"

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

if [ "$service" = 1 ]; then
  remove_desktop
  attach="tmux -L skylite-claude attach"
  # Lingering starts the user's services at boot, without anyone logging in.
  sudo loginctl enable-linger "$(id -un)"
  for _ in $(seq 20); do [ -S "/run/user/$(id -u)/systemd/private" ] && break; sleep 0.5; done
  mkdir -p "$(dirname "$unit_file")"
  install -m 644 "$unit_src" "$unit_file"
  userctl daemon-reload
  userctl enable --quiet "$unit"
  if userctl --quiet is-active "$unit"; then
    echo "Đang chạy rồi nên không khởi động lại. Để dùng cấu hình mới (sẽ ngắt việc Claude đang làm):"
    echo "    systemctl --user restart skylite-claude-rc"
  else
    userctl start "$unit" || die "Dịch vụ không chạy. Xem: systemctl --user status skylite-claude-rc"
    echo "Dịch vụ đã chạy, và sẽ tự chạy mỗi khi bật máy."
  fi
  echo
  echo "Lần đầu, mở cửa sổ của Claude:  $attach"
  echo "Đăng nhập nếu được hỏi, rồi trả lời y cho \"Enable Remote Control?\" và \"Trust $dir?\"."
  echo "Thoát ra mà không dừng: Ctrl+B rồi D. Sau đó mở claude.ai/code hoặc tab Code trong app Claude, chọn \"$name\"."
  echo "Tắt: ./claude-rc.sh --off"
  exit 0
fi

remove_service
mkdir -p "$(dirname "$autostart")"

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
