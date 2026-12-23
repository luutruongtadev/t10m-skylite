#!/usr/bin/env bash
# Sets up Skylite on a fresh Ubuntu VM in one go, run as root: creates the user,
# installs the desktop and its theme, Chrome, Claude Code with Remote Control at
# startup and Docker, serves the desktop over HTTPS (Selkies, and noVNC at /vnc)
# and prints the link.
#
#   curl -fsSL https://raw.githubusercontent.com/luutruongtadev/t10m-skylite/main/bootstrap.sh -o bootstrap.sh
#   sudo bash bootstrap.sh [--user NAME] [--allow IP]... [--public] [--desktop plasma]
#                          [--no-theme] [--no-apps] [--no-claude] [--no-vnc] [--no-https]
#
#   --allow IP   only this address may open the desktop (default: the one you SSH from)
#   --public     any address may; only the desktop password protects it
#   --desktop    xfce (default, lighter) or plasma (KDE Plasma, needs about 1 GB more RAM)
#
# Safe to run again: what is already done is kept.
set -euo pipefail

REPO_URL="https://github.com/luutruongtadev/t10m-skylite.git"
BRANCH="${SKYLITE_BRANCH:-main}"
SUDOERS_TMP=/etc/sudoers.d/90-skylite-setup

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nLỗi: %s\n' "$*" >&2; exit 1; }

user=dev desktop= theme=1 apps=1 claude=1 vnc=1 https=1 public=0 allowed=()
while [ $# -gt 0 ]; do
  case "$1" in
    --user) [ $# -ge 2 ] || die "--user cần tên user."; user="$2"; shift 2 ;;
    --allow) [ $# -ge 2 ] || die "--allow cần một IP."; allowed+=("$2"); shift 2 ;;
    --public) public=1; shift ;;
    --desktop) [ $# -ge 2 ] || die "--desktop cần xfce hoặc plasma."; desktop="$2"; shift 2 ;;
    --no-theme) theme=0; shift ;;
    --no-apps) apps=0; shift ;;
    --no-claude) claude=0; shift ;;
    --no-vnc) vnc=0; shift ;;
    --no-https) https=0; shift ;;
    --theme|--apps|--claude) shift ;;  # on by default now; kept for old commands
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) die "Không hiểu tùy chọn: $1" ;;
  esac
done

[ "$(id -u)" -eq 0 ] || die "Chạy bằng root: sudo bash $0"
[ -t 0 ] || die "Script cần hỏi mật khẩu. Tải file về rồi chạy, đừng dùng curl | bash."
[[ "$user" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || die "Tên user không hợp lệ: $user"
[ "$user" != root ] || die "Desktop không chạy bằng root. Chọn tên khác với --user."
[ "$public" = 0 ] || [ ${#allowed[@]} -eq 0 ] || die "--public không đi kèm --allow."
case "$desktop" in ""|xfce|plasma) ;; *) die "Desktop không hỗ trợ: $desktop. Chọn xfce hoặc plasma." ;; esac
. /etc/os-release
[ "${ID:-}" = ubuntu ] || [ "${ID_LIKE:-}" = debian ] || [ "${ID:-}" = debian ] || die "Chỉ hỗ trợ Ubuntu/Debian."
[ -d /run/systemd/system ] || die "Máy này không chạy systemd."

# Who to let in over HTTPS: the address this admin session comes from, unless told.
if [ "$https" = 1 ] && [ "$public" = 0 ] && [ ${#allowed[@]} -eq 0 ]; then
  # sudo drops SSH_CLIENT, so fall back to where this terminal's login came from.
  ssh_client="${SSH_CLIENT:-${SSH_CONNECTION:-}}"
  ip="${ssh_client%% *}"
  [ -n "$ip" ] || ip="$(who -m --ips 2>/dev/null | sed -n 's/.*(\(.*\)).*/\1/p' | head -n 1 || true)"
  ip="${ip#::ffff:}"
  # The link only works over IPv4, so an IPv6 address would lock its owner out.
  if [ -z "$ip" ] || [[ "$ip" = *:* ]]; then
    echo "Xem IPv4 của bạn: mở https://api.ipify.org trong trình duyệt."
    read -rp "IPv4 mạng của bạn (chỉ IP này mở được desktop): " ip
    [ -n "$ip" ] || die "Cần một IP. Hoặc chạy lại với --allow IP."
  fi
  allowed=("$ip")
fi
for ip in "${allowed[@]}"; do
  [[ "$ip" =~ ^[0-9.]+(/[0-9]+)?$ ]] || die "Không phải IPv4: $ip"
done

say "1/5 Gói cơ bản"
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends git sudo curl ca-certificates >/dev/null

say "2/5 User $user"
if id "$user" >/dev/null 2>&1; then
  echo "Đã có user $user, giữ nguyên mật khẩu."
else
  useradd -m -s /bin/bash "$user"
  echo "Đặt mật khẩu cho $user (dùng để SSH và sudo):"
  until passwd "$user"; do echo "Thử lại."; done
fi
usermod -aG sudo "$user"
home="$(getent passwd "$user" | cut -d: -f6)"
if [ -s /root/.ssh/authorized_keys ] && [ ! -s "$home/.ssh/authorized_keys" ]; then
  install -d -m 700 -o "$user" -g "$user" "$home/.ssh"
  install -m 600 -o "$user" -g "$user" /root/.ssh/authorized_keys "$home/.ssh/authorized_keys"
  echo "Đã chép SSH key của root sang $user."
fi

# The steps below run as the user and call sudo themselves. Let them, until this script ends.
trap 'rm -f "$SUDOERS_TMP"' EXIT
printf '%s ALL=(ALL) NOPASSWD:ALL\n' "$user" > "$SUDOERS_TMP"
chmod 440 "$SUDOERS_TMP"
visudo -cqf "$SUDOERS_TMP" || die "Không tạo được quyền sudo tạm."
as_user() { sudo -u "$user" -H "$@"; }

say "3/5 Tải mã nguồn"
dir="$home/t10m-skylite"
if [ -d "$dir/.git" ]; then
  as_user git -C "$dir" fetch -q origin "$BRANCH"
  as_user git -C "$dir" checkout -q "$BRANCH"
  as_user git -C "$dir" pull -q --ff-only origin "$BRANCH"
else
  as_user git clone -q -b "$BRANCH" "$REPO_URL" "$dir"
fi

say "4/5 Cài desktop"
if [ ! -s "$home/.config/selkies/password" ]; then
  echo "Đặt mật khẩu đăng nhập desktop trên trình duyệt (nên khác mật khẩu user):"
  while :; do
    read -rsp "Mật khẩu desktop: " pw; echo
    read -rsp "Nhập lại: " pw2; echo
    if [ -z "$pw" ]; then echo "Không được để trống."
    elif [ "$pw" != "$pw2" ]; then echo "Hai lần nhập không khớp."
    else break; fi
  done
  install -d -m 700 -o "$user" -g "$user" "$home/.config" "$home/.config/selkies"
  (umask 077; printf '%s\n' "$pw" > "$home/.config/selkies/password")
  chown "$user:" "$home/.config/selkies/password"
  unset pw pw2
fi
(cd "$dir" && as_user ./install.sh ${desktop:+--desktop "$desktop"}) </dev/null
[ "$theme" = 0 ] || (cd "$dir" && as_user ./theme.sh) </dev/null || echo "Không đổi được giao diện, bỏ qua."
if [ "$apps" = 1 ]; then
  say "Cài Chrome, Claude Code, Docker"
  (cd "$dir" && as_user ./apps.sh) </dev/null || echo "Chưa cài đủ ứng dụng. Chạy lại sau: cd ~/t10m-skylite && ./apps.sh"
fi
if [ "$claude" = 1 ]; then
  say "Claude Remote Control tự chạy cùng desktop"
  { [ "$apps" = 1 ] || (cd "$dir" && as_user ./apps.sh claude); } </dev/null &&
    (cd "$dir" && as_user ./claude-rc.sh) </dev/null ||
    echo "Chưa bật được Claude Remote Control. Chạy lại sau: cd ~/t10m-skylite && ./claude-rc.sh"
fi

# noVNC is reached only through the HTTPS link, which checks the password for it.
if [ "$vnc" = 1 ] && [ "$https" = 1 ]; then
  say "noVNC cùng desktop"
  (cd "$dir" && as_user ./vnc.sh) </dev/null || echo "Chưa bật được noVNC. Chạy lại sau: cd ~/t10m-skylite && ./vnc.sh"
fi

if [ "$https" = 0 ]; then
  say "Xong. Desktop chỉ nghe trong VM, vào bằng SSH:"
  echo "    ssh -N -L 8080:127.0.0.1:8080 $user@<IP của VM>   rồi mở http://localhost:8080"
  exit 0
fi

echo "Cần mở cổng TCP 80 và 443 trong tường lửa của nhà cung cấp VM."
if [ "$public" = 1 ]; then
  say "5/5 Bật HTTPS cho mọi IP"
  (cd "$dir" && as_user ./expose.sh --public) </dev/null
else
  say "5/5 Bật HTTPS cho IP: ${allowed[*]}"
  (cd "$dir" && as_user ./expose.sh "${allowed[@]}") </dev/null
fi

echo
echo "Đăng nhập desktop bằng user: $user và mật khẩu desktop vừa đặt."
echo "IP của bạn đổi thì SSH vào VM bằng $user rồi chạy: cd ~/t10m-skylite && ./expose.sh"
