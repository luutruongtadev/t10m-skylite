#!/usr/bin/env bash
# Installs the Skylite remote desktop for the current user. Safe to run again.
set -euo pipefail

SELKIES_VERSION="${SELKIES_VERSION:-2.3.1}"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV="$HOME/.local/share/skylite/venv"
ENV_FILE="$HOME/.config/skylite/env"
PASSWORD_FILE="$HOME/.config/selkies/password"
UNIT_DIR="$HOME/.config/systemd/user"

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nLỗi: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "Chạy bằng user thường, không dùng root hay sudo."
command -v apt-get >/dev/null || die "Script này chỉ hỗ trợ Ubuntu/Debian."
[ -d /run/systemd/system ] || die "Máy này không chạy systemd."

if [ ! -s "$PASSWORD_FILE" ]; then
  [ -t 0 ] || die "Chưa có mật khẩu. Chạy script trong terminal, hoặc ghi sẵn vào $PASSWORD_FILE."
  read -rsp "Đặt mật khẩu cho desktop: " pw; echo
  read -rsp "Nhập lại: " pw2; echo
  [ -n "$pw" ] || die "Mật khẩu không được để trống."
  [ "$pw" = "$pw2" ] || die "Hai lần nhập không khớp."
  mkdir -p "$(dirname "$PASSWORD_FILE")"
  (umask 077; printf '%s\n' "$pw" > "$PASSWORD_FILE")
  unset pw pw2
fi
chmod 600 "$PASSWORD_FILE"

say "Cài gói hệ thống"
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  xfce4 xfce4-terminal dbus-x11 libgl1 libegl1 libgl1-mesa-dri procps python3-venv curl

say "Cài Selkies $SELKIES_VERSION"
python3 -m venv "$VENV"
"$VENV/bin/pip" install --quiet --disable-pip-version-check "selkies==$SELKIES_VERSION"

say "Cài dịch vụ"
mkdir -p "$(dirname "$ENV_FILE")" "$UNIT_DIR"
[ -e "$ENV_FILE" ] || install -m 600 "$REPO_DIR/systemd/skylite.env.example" "$ENV_FILE"
install -m 644 "$REPO_DIR/systemd/skylite.service" "$UNIT_DIR/skylite.service"

# Lingering starts the user's services at boot, without anyone logging in.
sudo loginctl enable-linger "$(id -un)"
export XDG_RUNTIME_DIR="/run/user/$(id -u)"
for _ in $(seq 20); do [ -S "$XDG_RUNTIME_DIR/systemd/private" ] && break; sleep 0.5; done
systemctl --user daemon-reload
systemctl --user enable --quiet skylite.service

port="$(sed -n 's/^SELKIES_PORT=//p' "$ENV_FILE" | tail -n 1)"
port="${port:-8080}"
http_code() { curl -s --noproxy '*' -m 3 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/" || true; }

if systemctl --user --quiet is-active skylite.service; then
  say "Desktop đang chạy nên không khởi động lại. Để dùng bản mới (sẽ đóng mọi ứng dụng đang mở):"
  echo "    systemctl --user restart skylite"
else
  [ "$(http_code)" = 000 ] || die "Cổng $port đang có chương trình khác dùng. Tắt nó (có thể là Selkies bạn chạy tay), hoặc đổi SELKIES_PORT trong $ENV_FILE, rồi chạy lại."
  systemctl --user reset-failed skylite.service 2>/dev/null || true
  systemctl --user start skylite.service
  # 401 means the server is up and asks for a login.
  for _ in $(seq 60); do [ "$(http_code)" = 401 ] && break; sleep 0.5; done
  [ "$(http_code)" = 401 ] || die "Dịch vụ chưa trả lời ở cổng $port. Xem log: journalctl --user -u skylite -n 50"
  # The port answers even when the desktop behind it failed, which shows as a black screen.
  desktop_up() { pgrep -u "$(id -u)" -x xfwm4 >/dev/null && pgrep -u "$(id -u)" -x xfdesktop >/dev/null; }
  for _ in $(seq 60); do desktop_up && break; sleep 0.5; done
  desktop_up || die "Selkies đã chạy nhưng XFCE không lên. Xem log: journalctl --user -u skylite -n 100"
  say "Desktop đã chạy tại http://127.0.0.1:$port (user: $(id -un))"
fi

if command -v tailscale >/dev/null; then
  echo "Mở qua Tailscale:  sudo tailscale serve --bg $port"
else
  echo "Chưa có Tailscale. Cài theo https://tailscale.com/download rồi chạy: sudo tailscale serve --bg $port"
fi
