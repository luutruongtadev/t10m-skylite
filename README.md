# Skylite

Dùng VM Ubuntu như máy làm việc ngay trong trình duyệt, dựa trên [Selkies](https://github.com/selkies-project/selkies).

## Cài nhanh trên VM mới

Một lệnh cài hết: tạo user, cài desktop và giao diện, Chrome, Claude Code (tự chạy Remote Control mỗi khi bật máy), Docker, noVNC, bật HTTPS và in ra link. SSH vào VM bằng `root`, mở cổng TCP 80 và 443 trong tường lửa của nhà cung cấp, rồi chạy:

```bash
curl -fsSL https://raw.githubusercontent.com/luutruongtadev/t10m-skylite/main/bootstrap.sh -o bootstrap.sh && sudo bash bootstrap.sh
```

Script hỏi mật khẩu cho user `dev` và mật khẩu đăng nhập desktop. Mặc định chỉ IP bạn đang SSH vào mở được link.

| Tuỳ chọn | Tác dụng |
|---|---|
| `--public` | Mọi IP mở được link; chỉ còn mật khẩu desktop bảo vệ |
| `--allow IP` | Chỉ IP này mở được link (lặp lại để thêm IP) |
| `--user NAME` | Đổi tên user (mặc định `dev`) |
| `--desktop plasma` | Dùng KDE Plasma thay cho XFCE (xem [KDE Plasma](#kde-plasma)) |
| `--no-theme`, `--no-apps`, `--no-claude`, `--no-vnc` | Bỏ giao diện / Chrome, Claude Code, Docker / Claude tự chạy / noVNC |
| `--no-https` | Không mở ra ngoài, chỉ vào qua SSH |

Chạy lại bao nhiêu lần cũng được. Xong thì vào desktop, trong cửa sổ "Claude Remote Control" đăng nhập Claude một lần (xem mục [Claude Code tự chạy](#claude-code-tự-chạy-với-remote-control)).

Các mục dưới đây là từng bước riêng lẻ, dùng khi cần chỉnh một phần.

## Cài đặt

Cần Ubuntu có systemd và một user thường có quyền `sudo`. Trên VM:

```bash
./install.sh
```

Script cài XFCE và Selkies, hỏi mật khẩu, rồi tạo dịch vụ tự chạy khi VM khởi động. Muốn dùng KDE Plasma thì chạy `./install.sh --desktop plasma`. Chạy lại bao nhiêu lần cũng được; mật khẩu và cấu hình cũ được giữ nguyên.

Desktop chỉ nghe trên `127.0.0.1`. Để vào từ máy khác, cài [Tailscale](https://tailscale.com/download) trên cả hai máy, rồi chạy trên VM:

```bash
sudo tailscale serve --bg 8080
```

Mở địa chỉ `https://...ts.net` được in ra, đăng nhập bằng tên user Ubuntu và mật khẩu đã đặt.

## Vào thẳng bằng HTTPS qua IP công khai

Dành cho máy không cài được Tailscale. Mở cổng TCP 80 và 443 trong tường lửa của nhà cung cấp, rồi SSH vào VM từ chính mạng bạn sẽ dùng và chạy:

```bash
./expose.sh
```

Script in ra địa chỉ `https://...sslip.io`. Chỉ IP bạn đang SSH vào được; IP khác bị chặn trước khi tới trang đăng nhập. Chỉ dùng được IPv4: nếu bạn SSH bằng IPv6, chạy `./expose.sh <IPv4 của bạn>`.

Với `--public`, ai cũng tới được trang đăng nhập và chỉ còn mật khẩu desktop bảo vệ VM. Nên đặt mật khẩu dài.

| Việc | Lệnh |
|---|---|
| IP của bạn đổi | SSH lại rồi chạy `./expose.sh` |
| Cho nhiều IP (thay cả danh sách cũ) | `./expose.sh IP1 IP2` |
| Không chặn IP nào (điện thoại, 4G) | `./expose.sh --public` |
| Tắt | `./expose.sh --off` |

### VM trên Upwind Cloud

IP công khai của Upwind dùng chung cho nhiều máy, nên link `sslip.io` không tới được VM. Trên Upwind, mở cổng 80 kiểu **HTTP** ra Internet, rồi chạy với tên miền của cổng đó:

```bash
./expose.sh --upwind ten-cua-ban.upwind.run <IP của bạn>
```

- Link là `https://ten-cua-ban.upwind.run`; `/vnc` và `/edit` cũng nằm ở đó. Upwind lo HTTPS, không cần mở cổng 443.
- Xem IP của bạn tại https://api.ipify.org. Chạy lại lệnh trên (kể cả `--upwind`) khi IP đổi. Thay IP bằng `--public` để không chặn IP nào.
- Cần Caddy 2.8 trở lên để đọc đúng IP thật phía sau proxy; script tự nâng cấp từ kho chính thức của Caddy nếu máy có bản cũ.
- Bị chặn mà trang báo một IP lạ hoặc IP nội bộ (như `10.x`) thì proxy không chuyển IP thật của bạn tới VM, nên không lọc theo IP được.

## noVNC: cùng desktop, xem bằng VNC

Ngoài Selkies, có thể mở chính desktop đó bằng noVNC tại `https://...sslip.io/vnc`. Cửa sổ đang mở ở Selkies cũng hiện ở noVNC, vì hai bên cùng xem một màn hình. noVNC nhẹ CPU hơn và chữ nét hơn, nhưng giật hơn khi cuộn trang hay xem video, và không có âm thanh.

```bash
./vnc.sh         # bật
./vnc.sh --off   # tắt
```

- Dùng chung danh sách IP của `expose.sh` và chung user, mật khẩu desktop. Đổi mật khẩu desktop thì noVNC đổi theo, không cần chạy lại gì.
- Chỉ vào được qua link HTTPS của `expose.sh`. Bên trong VM, x11vnc không mở cổng TCP nào; noVNC nghe trên `127.0.0.1:6080` và chỉ nhận yêu cầu mang khoá bí mật do Caddy thêm vào (khoá nằm ở `~/.config/skylite/vnc-secret`).
- noVNC đi theo desktop: khởi động lại `skylite` thì noVNC tự nối lại sau vài giây.
- Đổi `SELKIES_PORT` thì chạy lại `./vnc.sh`.
- `/vnc` co hình cho vừa cửa sổ. Trong cài đặt của noVNC, đừng chọn **Remote Resizing**: nó đổi luôn kích thước màn hình bên Selkies.

## KDE Plasma

Plasma đẹp và tuỳ chỉnh được nhiều hơn XFCE, nhưng tốn thêm khoảng 1 GB RAM. VM không có GPU nên mọi hiệu ứng đều do CPU vẽ, vì vậy nên dùng VM từ 4 GB RAM trở lên.

```bash
./install.sh --desktop plasma            # chuyển sang Plasma
systemctl --user restart skylite         # đóng mọi ứng dụng đang mở, rồi mở Plasma
./theme.sh                               # Breeze tối (--light: sáng)
./install.sh --desktop xfce              # quay về XFCE, rồi restart như trên
```

- Khoá màn hình tự động và trình đánh chỉ mục file (Baloo) được tắt sẵn: trang đăng nhập trên trình duyệt đã bảo vệ desktop, còn Baloo làm CPU bận liên tục.
- Cửa sổ Claude Remote Control mở bằng Konsole. noVNC dùng được như với XFCE.
- Cài theme thêm thì vào **System Settings → Appearance → Global Theme → Get New**.

## Giao diện đẹp hơn

Chạy khi desktop đang bật, bằng cùng user đã cài:

```bash
./theme.sh           # tối
./theme.sh --light   # sáng
./theme.sh --reset   # về mặc định của desktop
```

Dùng được cho cả XFCE và KDE Plasma; script tự nhận desktop đang chạy.

## Chrome, Claude Code, Docker

```bash
./apps.sh                  # cả ba
./apps.sh claude docker    # chỉ cái cần
```

- **Claude Code:** mở terminal mới trên desktop, gõ `claude` rồi đăng nhập. Cần gói Claude trả phí hoặc tài khoản Console.
- **Docker:** khởi động lại VM một lần để dùng `docker` không cần `sudo`. User trong nhóm `docker` có quyền ngang root.
- **Cổng của Docker** (`-p 3000:3000`) mặc định chỉ mở trên `127.0.0.1`, vì Docker bỏ qua tường lửa `ufw`. Muốn mở ra ngoài, ghi rõ `-p 0.0.0.0:3000:3000`.

## Claude Code tự chạy với Remote Control

Mỗi khi desktop khởi động (tức là ngay khi bật VM), một cửa sổ Terminal tự mở và chạy `claude remote-control` trong `~/work`. Nếu bị thoát, nó tự chạy lại. Từ đó bạn dùng Claude trên VM qua claude.ai/code hoặc tab **Code** trong ứng dụng Claude.

```bash
./claude-rc.sh                              # thư mục ~/work, tên là hostname của VM
./claude-rc.sh --dir ~/code --name Workstation
./claude-rc.sh --off                        # tắt
```

Cần cài Claude Code trước (`./apps.sh claude`) và có gói Pro, Max, Team hoặc Enterprise; API key không dùng được. Lần đầu, trong cửa sổ "Claude Remote Control" trên desktop: đăng nhập theo hướng dẫn, rồi trả lời `y` cho **Enable Remote Control?** và **Trust …?**. Qua SSH thì xem bằng `tmux attach -t claude`; thoát ra mà không dừng bằng Ctrl+B rồi D.

### Không cần desktop

Trên VM không cài desktop, thêm `--service`: systemd chạy Claude ngay khi bật máy, không cần ai đăng nhập. Chỉ cần Ubuntu/Debian có systemd và một user thường có quyền `sudo`:

```bash
git clone https://github.com/luutruongtadev/t10m-skylite.git ~/t10m-skylite
cd ~/t10m-skylite
./apps.sh claude
./claude-rc.sh --service                    # nhận cả --dir và --name
tmux -L skylite-claude attach               # lần đầu: đăng nhập, rồi trả lời y
```

| Việc | Lệnh |
|---|---|
| Mở cửa sổ của Claude (thoát: Ctrl+B rồi D) | `tmux -L skylite-claude attach` |
| Trạng thái | `systemctl --user status skylite-claude-rc` |
| Khởi động lại (**ngắt việc Claude đang làm**) | `systemctl --user restart skylite-claude-rc` |
| Tắt | `./claude-rc.sh --off` |

Mỗi lúc chỉ dùng một cách: chạy `./claude-rc.sh --service` thì bỏ cửa sổ trên desktop, chạy `./claude-rc.sh` không có `--service` thì bỏ dịch vụ. Chuyển qua lại sẽ ngắt việc Claude đang làm.

Claude Code không có hướng dẫn chính thức để chạy Remote Control như một dịch vụ, nên cả hai cách đều tự dựng: chạy trong tmux và lặp lại khi thoát.

## Xem và sửa file từ Claude web và mobile

Skill `/view` tạo một trang riêng tư trên claude.ai (artifact), dùng tốt trên điện thoại: cây thư mục, tìm kiếm, trình soạn thảo có hàng phím cho code, thay đổi chưa commit và 5 commit gần nhất. Cài một lần cho mọi dự án:

```bash
./skills.sh         # cài hoặc cập nhật
./skills.sh --off   # gỡ
```

| Gõ trong Claude | Kết quả |
|---|---|
| `/view` | Danh sách dự án trong thư mục đang mở hoặc `~/work` |
| `/view t10m-skylite` | Trang của dự án đó; gõ lại để cập nhật trên cùng link |
| `/view ~/.config/skylite` | Trang của một thư mục bất kỳ |
| `/view ~/.bashrc` | Trang của đúng một file, kể cả file nằm ngay trong `~/` |
| `/view apply t10m-skylite` | Ghi các bản sửa đã lưu trên trang vào file thật, và làm các yêu cầu đã ghi |

- Bấm **Lưu** trên trang chỉ giữ bản sửa trong kho riêng của trang. File trên VM chỉ đổi khi bạn nhắn `apply`. Nếu file trên VM đã đổi trong lúc đó, Claude dừng và hỏi.
- **Hỏi**: chọn vài dòng rồi ghi yêu cầu; Claude làm cùng lúc với `apply`.
- Chưa tạo, xoá hay đổi tên file được từ trang; hãy nhờ Claude.
- Nội dung file được tải lên claude.ai. File thường chứa bí mật (`.env`, khoá SSH, thông tin đăng nhập...) bị bỏ qua, và nếu phần còn lại có chuỗi giống khoá hay token thì không tạo trang. Bộ lọc này không bắt được mọi trường hợp.
- `~/work` không cần là git repo; chỉ từng dự án bên trong mới cần, để thấy thay đổi và commit. Không mở được cả thư mục home. File tự sinh, file nhị phân và file trên 300 KB chỉ hiện tên.
- Cần đăng nhập Claude Code bằng tài khoản claude.ai; API key không tạo được artifact.

## Sửa file ngay trong trình duyệt, không cần Claude

Editor nhẹ tại `https://...sslip.io/edit`, cùng giao diện với trang của `/view` nhưng chạy trên VM: bấm **Lưu** là ghi thẳng vào file, không tốn token. Cần bật link HTTPS bằng `./expose.sh` trước.

```bash
./edit.sh         # bật, hoặc cập nhật sau git pull
./edit.sh --off   # tắt
```

- Đăng nhập bằng user và mật khẩu desktop, theo cùng danh sách IP của `expose.sh`. Trang đầu liệt kê các dự án trong `~/work` và `~/`; ô bên dưới mở thư mục hay file bất kỳ trong `~/`, ví dụ `~/.bashrc`.
- Quay lại tab là trang đọc lại file trên VM. Nếu file đã đổi trong lúc bạn sửa (chẳng hạn Claude vừa sửa), trang không ghi đè mà báo và cho ghép hai bản.
- File thường chứa bí mật không hiện và không ghi được. Chưa tạo, xoá, đổi tên file hay commit được từ trang.
- Editor nghe trên `127.0.0.1:6081` và chỉ nhận yêu cầu mang khoá bí mật do Caddy thêm vào (khoá nằm ở `~/.config/skylite/edit-secret`). Đổi `SELKIES_PORT` thì chạy lại `./edit.sh`.

## Vận hành

Các lệnh `systemctl --user` dưới đây chạy qua SSH. Trong terminal trên desktop, chúng báo `Failed to get LoadState` vì desktop có bus riêng; chạy dòng này trước trong terminal đó:

```bash
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus XDG_RUNTIME_DIR=/run/user/$(id -u)
```

| Việc | Lệnh |
|---|---|
| Trạng thái | `systemctl --user status skylite` |
| Xem log | `journalctl --user -u skylite -f` |
| Log của noVNC | `journalctl --user -u skylite-vnc -u skylite-novnc -f` |
| Khởi động lại (**đóng mọi ứng dụng đang mở**) | `systemctl --user restart skylite` |
| Đổi mật khẩu | Sửa `~/.config/selkies/password`, rồi khởi động lại |
| Đổi cổng, chất lượng hình | Sửa `~/.config/skylite/env`, rồi khởi động lại |
| Nâng cấp Selkies | `SELKIES_VERSION=x.y.z ./install.sh`, rồi khởi động lại |

Đóng tab trình duyệt không đóng ứng dụng trên VM.

## Portal quản lý VM (Vercel)

`portal/` là trang Next.js có mật khẩu, dùng [API v2 của CloudFly](https://docs.cloudfly.vn/api) để:

- xem trạng thái, IP, cấu hình, hệ điều hành, mức dùng CPU/RAM và giá theo giờ của VM;
- bật, tắt, khởi động lại (thường hoặc ngắt nguồn);
- mở desktop, hoặc mở màn hình console của CloudFly khi desktop không lên.

Khoá API chỉ nằm trên máy chủ Vercel, không gửi xuống trình duyệt. Khoá này có toàn quyền trên tài khoản CloudFly, nên đừng bật giới hạn IP cho nó (IP của Vercel thay đổi) và đừng đưa nó vào đâu khác.

Theo tài liệu CloudFly, máy **theo giờ** vẫn bị tính phí ổ đĩa và IP khi đã tắt.

1. Trên Vercel, chọn **Add New > Project** và import repo này.
2. Đặt **Root Directory** là `portal`.
3. Thêm các biến môi trường:

| Biến | Giá trị |
|---|---|
| `CLOUDFLY_API_TOKEN` | Khoá API, lấy ở my.cloudfly.vn → **Tài khoản → Truy cập API** |
| `PORTAL_PASSWORD` | Ít nhất 8 ký tự; nên tạo ngẫu nhiên bằng `openssl rand -base64 24` |

4. Bấm **Deploy**. Đổi biến môi trường xong phải deploy lại mới có tác dụng.

Đăng nhập lần đầu, portal mở trang **Cấu hình** để chọn VM và địa chỉ desktop. Phần này được nhớ riêng trên từng trình duyệt. Muốn đặt sẵn cho mọi trình duyệt thì thêm biến `CLOUDFLY_INSTANCE_ID` và `DESKTOP_URL`.

Đổi `PORTAL_PASSWORD` sẽ đăng xuất mọi thiết bị. Nhập sai 5 lần thì phải đợi 15 phút.

Nếu trang đăng nhập báo thiếu hoặc sai `PORTAL_PASSWORD`, sửa biến trên Vercel rồi vào **Deployments → Redeploy**: biến mới chỉ có tác dụng ở bản deploy sau.

Chạy trên máy: vào `portal/`, chép `.env.example` thành `.env.local`, điền giá trị, rồi `npm install && npm run dev`.

## Gỡ

```bash
./vnc.sh --off
./edit.sh --off
systemctl --user disable --now skylite
rm -r ~/.config/systemd/user/skylite.service ~/.config/skylite ~/.config/selkies ~/.local/share/skylite
sudo tailscale serve reset   # xóa mọi cấu hình serve trên máy
```

Các gói apt (XFCE...) và chế độ linger được giữ lại; tắt linger bằng `sudo loginctl disable-linger "$USER"`.
