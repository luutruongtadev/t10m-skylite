#!/usr/bin/env bash
# Serves the desktop over HTTPS on the VM's public IP, to allowed addresses only
# unless told otherwise.
#   ./expose.sh                allow the address this SSH session comes from
#   ./expose.sh IP [IP...]     allow exactly these addresses or CIDR ranges
#   ./expose.sh --public       allow every address; only the password protects it
#   ./expose.sh --upwind HOST [IP...|--public]
#                              the same behind Upwind Cloud's proxy, where HOST is
#                              the public name of the VM's HTTP port 80
#   ./expose.sh --off          stop serving it
set -euo pipefail

CADDYFILE=/etc/caddy/Caddyfile
# Extra routes for the same site, such as /vnc/ from vnc.sh. They may hold secrets.
INCLUDE_DIR=/etc/caddy/skylite.d
MARKER="# Managed by skylite expose.sh"
# Exists while Caddy is being installed by this script but not configured yet.
PENDING=/etc/caddy/.skylite-pending

say() { printf '\n==> %s\n' "$*"; }
die() { printf '\nLỗi: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "Chạy bằng user đã cài desktop, không dùng root hay sudo."

if [ "${1:-}" = --off ]; then
  sudo grep -qsF "$MARKER" "$CADDYFILE" || die "Chưa bật nên không có gì để tắt."
  sudo systemctl disable --now caddy
  say "Đã tắt. Desktop chỉ còn vào được qua SSH hoặc Tailscale."
  exit 0
fi

# Upwind ends HTTPS itself and passes plain HTTP to port 80. The public address is
# shared, so a certificate for it can never be issued here.
upwind=
if [ "${1:-}" = --upwind ]; then
  upwind="${2:-}"
  upwind="${upwind#https://}" upwind="${upwind%/}"
  [[ "$upwind" =~ ^[a-z0-9]([a-z0-9.-]*[a-z0-9])?\.[a-z]+$ ]] || die "Thiếu tên miền của cổng 80 trên Upwind. Ví dụ: ./expose.sh --upwind ten-cua-ban.upwind.run"
  shift 2
fi

public=0
if [ "${1:-}" = --public ]; then
  [ $# -eq 1 ] || die "--public không đi kèm IP."
  public=1 allowed=()
  # Anyone can now guess at the login, and nothing limits how often.
  pw="$(head -n 1 "$HOME/.config/selkies/password" 2>/dev/null || true)"
  [ ${#pw} -ge 12 ] || echo "Lưu ý: mật khẩu desktop ngắn, dễ bị dò ra khi mở cho mọi IP."
  unset pw
elif [ $# -gt 0 ]; then
  allowed=("$@")
else
  client="${SSH_CLIENT:-}"
  client="${client%% *}"
  client="${client#::ffff:}"
  [ -n "$client" ] || die "Không biết IP của bạn vì đây không phải phiên SSH. Chạy: ./expose.sh <IP của bạn>"
  case "$client" in *:*) die "Bạn đang SSH bằng IPv6 ($client), còn link desktop chỉ chạy trên IPv4. Mở https://api.ipify.org trong trình duyệt để xem IPv4 của bạn, rồi chạy: ./expose.sh <IPv4>" ;; esac
  allowed=("$client")
fi
[ "$public" = 1 ] || UPWIND="$upwind" python3 - "${allowed[@]}" <<'PY' || die "Danh sách IP không hợp lệ."
import ipaddress, os, sys
for a in sys.argv[1:]:
    try:
        net = ipaddress.ip_network(a, strict=False)
    except ValueError:
        sys.exit(f"Không phải IP: {a}")
    if net.version != 4:
        sys.exit(f"Link desktop chỉ chạy trên IPv4, không dùng được: {a}")
    if net.prefixlen < 16:
        sys.exit(f"Dải quá rộng: {a}")
    # Upwind's own proxy has a private address, so allowing one could let everyone in.
    if os.environ["UPWIND"] and not net.is_global:
        sys.exit(f"{a} là địa chỉ nội bộ, không phải IP của bạn. Mở https://api.ipify.org trong trình duyệt để xem IP, rồi thêm nó vào cuối lệnh.")
PY

if command -v caddy >/dev/null && ! sudo test -e "$PENDING"; then
  sudo grep -qsF "$MARKER" "$CADDYFILE" || die "Máy này đã dùng Caddy cho việc khác ($CADDYFILE). Script không ghi đè."
fi

port="$(sed -n 's/^SELKIES_PORT=//p' "$HOME/.config/skylite/env" 2>/dev/null | tail -n 1 || true)"
port="${port:-8080}"
code() { curl -s --noproxy '*' -m 5 -o /dev/null -w '%{http_code}' "$@" || true; }
# Without its own login, nothing but the address list would protect the desktop.
[ "$(code "http://127.0.0.1:$port/")" = 401 ] || die "Desktop chưa chạy hoặc không hỏi mật khẩu ở cổng $port. Kiểm tra: systemctl --user status skylite"

local_ip="$(ip -4 route get 1.1.1.1 | sed -n 's/.* src \([0-9.]*\).*/\1/p')"
public_ip="${PUBLIC_IP:-}"
if [ -z "$upwind" ] && [ -z "$public_ip" ]; then
  if python3 -c 'import ipaddress,sys; sys.exit(not ipaddress.ip_address(sys.argv[1]).is_global)' "$local_ip"; then
    public_ip="$local_ip"
  else
    public_ip="$(curl -4fsS -m 10 https://api.ipify.org)" || die "Không tìm được IP công khai. Chạy: PUBLIC_IP=<IP của VM> ./expose.sh"
  fi
fi
# sslip.io resolves this name to the address inside it, which a certificate needs.
domain="${upwind:-${public_ip//./-}.sslip.io}"

add_caddy_repo() {
  local key
  key="$(curl -fsSL -m 30 https://dl.cloudsmith.io/public/caddy/stable/gpg.key)" || die "Không tải được khoá của kho Caddy."
  sudo install -d -m 755 /etc/apt/keyrings
  printf '%s\n' "$key" | sudo tee /etc/apt/keyrings/caddy-stable.asc >/dev/null
  echo "deb [signed-by=/etc/apt/keyrings/caddy-stable.asc] https://dl.cloudsmith.io/public/caddy/stable/deb/debian any-version main" |
    sudo tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
  sudo apt-get update -qq
}
# Older versions can only read the visitor's address in a way the visitor can fake.
caddy_reads_proxy() {
  local v
  v="$(caddy version | sed -n 's/^v\{0,1\}\([0-9][0-9.]*\).*/\1/p')"
  [ -n "$v" ] && [ "$(printf '%s\n' 2.8 "$v" | sort -V | head -n 1)" = 2.8 ]
}

if ! command -v caddy >/dev/null || sudo test -e "$PENDING"; then
  busy="$(sudo ss -Hltnp "( sport = :80 or sport = :443 )" | grep -E "(0\.0\.0\.0|\*|\[::\]|${local_ip//./\\.}):(80|443) " || true)"
  [ -z "$busy" ] || die "Cổng 80 hoặc 443 đang có chương trình khác dùng:"$'\n'"$busy"
  say "Cài Caddy"
  sudo apt-get update -qq
  if ! apt-cache show caddy >/dev/null 2>&1; then
    # Ubuntu 22.04 and older do not package Caddy, so use its official repository.
    add_caddy_repo
  fi
  sudo install -d -m 755 /etc/caddy
  sudo touch "$PENDING"
  # The package starts Caddy with a public sample page, so hold it until configured.
  sudo systemctl mask --quiet caddy
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends caddy || die "Không cài được Caddy. Chạy lại script để thử tiếp."
fi

if [ -n "$upwind" ] && ! caddy_reads_proxy; then
  say "Nâng cấp Caddy"
  add_caddy_repo
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends -o Dpkg::Options::=--force-confold caddy || die "Không nâng cấp được Caddy."
  caddy_reads_proxy || die "Cần Caddy 2.8 trở lên, máy đang có $(caddy version)."
fi

say "Cấu hình"
site="$domain" proxies= matcher=remote_ip seen=http.request.remote.host
if [ -n "$upwind" ]; then
  site=":80" matcher=client_ip seen=client_ip
  # Take the last address the proxy did not add itself; earlier ones can be made up.
  proxies="		trusted_proxies static private_ranges 100.64.0.0/10
		trusted_proxies_strict"
fi
filter=
if [ "$public" = 0 ]; then
  filter="		@denied not $matcher ${allowed[*]}
		respond @denied \"IP {$seen} is not allowed.\" 403"
fi
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
cat > "$tmp" <<CADDY
$MARKER
# Link: https://$domain
{
	servers {
		protocols h1 h2
$proxies
	}
}

$site {
	bind $local_ip
	# In a route, the address check runs first, whatever the routes added below.
	route {
$filter
		import $INCLUDE_DIR/*.caddy
		reverse_proxy 127.0.0.1:$port
	}
}
CADDY
sudo install -d -m 750 "$INCLUDE_DIR"
sudo chgrp -R caddy "$INCLUDE_DIR"
# Run as root: the routes in $INCLUDE_DIR are readable by Caddy only.
sudo caddy validate --adapter caddyfile --config "$tmp" >/dev/null 2>&1 || die "Cấu hình Caddy không hợp lệ."
sudo install -m 644 "$tmp" "$CADDYFILE"
if sudo test -e "$PENDING"; then
  sudo systemctl unmask --quiet caddy
  sudo rm -f "$PENDING"
fi
if command -v ufw >/dev/null && sudo ufw status | grep -q '^Status: active'; then
  sudo ufw allow 80/tcp >/dev/null
  sudo ufw allow 443/tcp >/dev/null
fi
sudo systemctl enable --quiet caddy
sudo systemctl restart caddy

if [ -n "$upwind" ]; then
  say "Kiểm tra"
  ready=
  for _ in $(seq 10); do
    case "$(code "http://$local_ip/")" in 401|403) ready=1; break ;; esac
    sleep 1
  done
  [ -n "$ready" ] || die "Caddy chưa trả lời ở cổng 80. Log: sudo journalctl -u caddy -n 50"
  case "$(code "https://$domain/")" in
    401|403) ;;
    *) echo "Lưu ý: từ VM chưa mở được https://$domain. Trên Upwind, cổng 80 phải là HTTP, được mở ra Internet và có đúng tên miền này." ;;
  esac
else
  say "Đợi chứng chỉ HTTPS"
  ready=
  for _ in $(seq 30); do
    case "$(code --resolve "$domain:443:$local_ip" "https://$domain/")" in 401|403) ready=1; break ;; esac
    sleep 2
  done
  if [ -z "$ready" ]; then
    sudo journalctl -u caddy -n 200 --no-pager -o cat | grep -o '"detail":"[^"]*"' | tail -n 2 || true
    die "Chưa lấy được chứng chỉ. Mở cổng TCP 80 và 443 trong tường lửa của nhà cung cấp, rồi chạy lại. VM trên Upwind thì dùng: ./expose.sh --upwind <tên miền của cổng 80>. Log: sudo journalctl -u caddy -n 50"
  fi
fi
say "Xong: https://$domain"
! sudo test -e "$INCLUDE_DIR/vnc.caddy" || echo "noVNC (cùng desktop): https://$domain/vnc"
! sudo test -e "$INCLUDE_DIR/edit.caddy" || echo "Editor: https://$domain/edit"
if [ "$public" = 1 ]; then
  echo "Mọi IP đều mở được trang đăng nhập. Chặn lại: ./expose.sh ${upwind:+--upwind $upwind }<IP của bạn>"
else
  echo "Chỉ các IP này vào được: ${allowed[*]}"
fi
