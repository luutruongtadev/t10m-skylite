#!/usr/bin/env bash
# Adds a light code editor for the files on this VM, in the browser at /edit on the
# HTTPS link of expose.sh, behind the same address list and desktop password.
#   ./edit.sh        set up and start, or update after git pull
#   ./edit.sh --off  stop it and remove the setup
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARE="$HOME/.local/share/skylite"
UNIT_DIR="$HOME/.config/systemd/user"
SECRET="$HOME/.config/skylite/edit-secret"
CADDYFILE=/etc/caddy/Caddyfile
MARKER="# Managed by skylite expose.sh"
INCLUDE_DIR=/etc/caddy/skylite.d
ROUTE="$INCLUDE_DIR/edit.caddy"
EDIT_PORT=6081

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nLỗi: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "Chạy bằng user đã cài desktop, không dùng root hay sudo."
# A terminal on the desktop has the session's own runtime directory and bus, where
# neither systemd nor the services' sockets are.
export XDG_RUNTIME_DIR="/run/user/$(id -u)"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"

caddy_managed() { sudo grep -qsF "$MARKER" "$CADDYFILE"; }
reload_caddy() {
  sudo caddy validate --adapter caddyfile --config "$CADDYFILE" >/dev/null 2>&1 || die "Cấu hình Caddy không hợp lệ. Xem: sudo caddy validate --config $CADDYFILE"
  sudo systemctl reload caddy
}

if [ "${1:-}" = --off ]; then
  systemctl --user disable --now --quiet skylite-edit.service 2>/dev/null || true
  rm -rf "$UNIT_DIR/skylite-edit.service" "$SHARE/skylite-edit" "$SHARE/edit" "$SECRET"
  systemctl --user daemon-reload
  if sudo test -e "$ROUTE"; then
    sudo rm -f "$ROUTE"
    ! caddy_managed || ! systemctl is-active --quiet caddy || reload_caddy
  fi
  echo "Đã tắt editor."
  exit 0
fi
[ $# -eq 0 ] || die "Không hiểu tùy chọn: $1"
[ -e "$UNIT_DIR/skylite.service" ] || die "Chưa cài desktop. Chạy ./install.sh trước."

systemctl --user --quiet is-active skylite.service || die "Desktop chưa chạy. Bật: systemctl --user start skylite"
code() { curl -s --noproxy '*' -m 3 -o /dev/null -w '%{http_code}' "$@" || true; }
if ! systemctl --user --quiet is-active skylite-edit.service && [ "$(code "http://127.0.0.1:$EDIT_PORT/")" != 000 ]; then
  die "Cổng $EDIT_PORT đang có chương trình khác dùng. Tắt nó rồi chạy lại."
fi

command -v git >/dev/null || sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git >/dev/null

say "Cài dịch vụ"
mkdir -p "$SHARE" "$UNIT_DIR" "$(dirname "$SECRET")"
if [ ! -s "$SECRET" ]; then
  # Only Caddy sends this to the editor, once the desktop password is checked.
  (umask 077; head -c 32 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' > "$SECRET")
fi
chmod 600 "$SECRET"
install -m 755 "$REPO_DIR/systemd/skylite-edit" "$SHARE/"
rm -rf "$SHARE/edit"
mkdir -p "$SHARE/edit"
cp -R "$REPO_DIR/skills/view/scripts" "$REPO_DIR/skills/view/assets" "$SHARE/edit/"
install -m 644 "$REPO_DIR/systemd/skylite-edit.service" "$UNIT_DIR/"
systemctl --user daemon-reload
systemctl --user enable --quiet skylite-edit.service
systemctl --user restart skylite-edit.service

auth="$(printf 'skylite:%s' "$(cat "$SECRET")" | base64 -w 0)"
for _ in $(seq 20); do [ "$(code -H "Authorization: Basic $auth" "http://127.0.0.1:$EDIT_PORT/")" = 200 ] && break; sleep 0.5; done
[ "$(code -H "Authorization: Basic $auth" "http://127.0.0.1:$EDIT_PORT/")" = 200 ] ||
  die "Editor chưa chạy. Xem log: journalctl --user -u skylite-edit -n 50"

say "Thêm đường /edit vào link HTTPS"
port="$(sed -n 's/^SELKIES_PORT=//p' "$HOME/.config/skylite/env" 2>/dev/null | tail -n 1 || true)"
port="${port:-8080}"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
cat > "$tmp" <<CADDY
# Managed by skylite edit.sh
redir /edit /edit/ 308
handle_path /edit/* {
	# Selkies checks the desktop password, so it stays the one password to change.
	forward_auth 127.0.0.1:$port {
		uri /
	}
	reverse_proxy 127.0.0.1:$EDIT_PORT {
		header_up Authorization "Basic $auth"
	}
}
CADDY
sudo install -d -m 750 "$INCLUDE_DIR"
sudo install -m 640 "$tmp" "$ROUTE"
if getent group caddy >/dev/null; then sudo chgrp -R caddy "$INCLUDE_DIR"; fi

if ! caddy_managed; then
  echo "Editor sẽ có ở <link HTTPS>/edit khi bật HTTPS bằng ./expose.sh"
  exit 0
fi
if ! sudo grep -qF "import $INCLUDE_DIR/" "$CADDYFILE"; then
  # Written by an older expose.sh: write it again for the same addresses.
  allowed="$(sudo sed -n 's/^[[:space:]]*@denied not remote_ip //p' "$CADDYFILE" | head -n 1)"
  if [ -n "$allowed" ]; then
    # shellcheck disable=SC2086
    "$REPO_DIR/expose.sh" $allowed </dev/null
  else
    "$REPO_DIR/expose.sh" --public </dev/null
  fi
else
  reload_caddy
fi
# An older expose.sh wrote no link line, only the site's own name.
domain="$(sudo sed -n -e 's|^# Link: https://||p' -e 's/^\([0-9-]*\.sslip\.io\) {$/\1/p' "$CADDYFILE" | head -n 1)"
say "Xong: https://$domain/edit"
echo "Đăng nhập bằng user $(id -un) và mật khẩu desktop."
