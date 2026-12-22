#!/usr/bin/env bash
# Installs Google Chrome, Claude Code and Docker for the current user. Safe to run again.
#   ./apps.sh                          all three
#   ./apps.sh chrome claude docker     only the ones named
set -euo pipefail

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nLỗi: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "Chạy bằng user đã cài desktop, không dùng root hay sudo."
command -v apt-get >/dev/null || die "Script này chỉ hỗ trợ Ubuntu/Debian."
[ $# -gt 0 ] || set -- claude docker chrome
for app in "$@"; do
  case "$app" in chrome|claude|docker) ;; *) die "Không có ứng dụng này: $app. Chọn trong: chrome claude docker" ;; esac
done

arch="$(dpkg --print-architecture)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
apt_install() { sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@" >/dev/null; }

install_chrome() {
  if command -v google-chrome >/dev/null; then
    echo "Đã có Chrome."
  else
    [ "$arch" = amd64 ] || die "Chrome cho Linux cần máy amd64, máy này là $arch."
    curl -fsSL -o "$tmp/chrome.deb" https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
    chmod 755 "$tmp"   # lets apt's own user read the file
    # The package also adds Google's apt repository, so Chrome updates with the system.
    apt_install "$tmp/chrome.deb"
  fi
  # XFCE opens links through this file. A browser chosen earlier is kept.
  local helpers="$HOME/.config/xfce4/helpers.rc"
  if ! grep -qs '^WebBrowser=' "$helpers"; then
    mkdir -p "$(dirname "$helpers")"
    echo 'WebBrowser=google-chrome' >> "$helpers"
  fi
}

install_claude() {
  if [ -x "$HOME/.local/bin/claude" ]; then
    echo "Đã có Claude Code. Nó tự cập nhật."
  else
    curl -fsSL -o "$tmp/claude.sh" https://claude.ai/install.sh
    bash "$tmp/claude.sh"
  fi
  # Terminals on the desktop are not login shells, so they skip ~/.profile.
  # shellcheck disable=SC2016
  local line='export PATH="$HOME/.local/bin:$PATH"'
  grep -qsxF "$line" "$HOME/.bashrc" || printf '\n%s\n' "$line" >> "$HOME/.bashrc"
}

install_docker() {
  # Docker's published ports bypass ufw. Without this, "-p 3000:3000" would be open to
  # the internet on a VM with a public IP. Written first, so Docker never runs without it.
  if ! sudo test -e /etc/docker/daemon.json; then
    cat > "$tmp/daemon.json" <<'JSON'
{
  "ip": "127.0.0.1",
  "default-network-opts": {
    "bridge": { "com.docker.network.bridge.host_binding_ipv4": "127.0.0.1" }
  }
}
JSON
    sudo install -D -m 644 "$tmp/daemon.json" /etc/docker/daemon.json
    if command -v docker >/dev/null; then
      echo "Docker có sẵn sẽ chỉ mở cổng trên 127.0.0.1 từ lần khởi động lại sau: sudo systemctl restart docker"
    fi
  elif ! sudo grep -q 127.0.0.1 /etc/docker/daemon.json; then
    echo "Giữ nguyên /etc/docker/daemon.json. Lưu ý: cổng mở bằng -p có thể vào được từ Internet."
  fi

  if command -v docker >/dev/null; then
    echo "Đã có Docker."
  else
    local ID VERSION_CODENAME
    # shellcheck source=/dev/null
    . /etc/os-release
    case "$ID" in ubuntu|debian) ;; *) die "Chưa hỗ trợ cài Docker trên $ID." ;; esac
    curl -fsSL -o "$tmp/docker.asc" "https://download.docker.com/linux/$ID/gpg"
    sudo install -D -m 644 "$tmp/docker.asc" /etc/apt/keyrings/docker.asc
    echo "deb [arch=$arch signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/$ID $VERSION_CODENAME stable" |
      sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
    sudo apt-get update -qq
    apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  fi
  if [[ " $(id -nG "$(id -un)") " != *" docker "* ]]; then
    sudo usermod -aG docker "$(id -un)"
    echo "Khởi động lại VM một lần để dùng docker không cần sudo."
  fi
}

say "Chuẩn bị"
sudo apt-get update -qq
apt_install ca-certificates curl

for app in "$@"; do
  say "Cài $app"
  "install_$app"
done

say "Xong: $*"
