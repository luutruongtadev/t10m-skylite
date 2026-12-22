# Skylite

Dùng VM Ubuntu như máy làm việc ngay trong trình duyệt, dựa trên [Selkies](https://github.com/selkies-project/selkies).

## Cài đặt

Cần Ubuntu có systemd và một user thường có quyền `sudo`. Trên VM:

```bash
./install.sh
```

Script cài XFCE và Selkies, hỏi mật khẩu, rồi tạo dịch vụ tự chạy khi VM khởi động. Chạy lại bao nhiêu lần cũng được; mật khẩu và cấu hình cũ được giữ nguyên.

Desktop chỉ nghe trên `127.0.0.1`. Để vào từ máy khác, cài [Tailscale](https://tailscale.com/download) trên cả hai máy, rồi chạy trên VM:

```bash
sudo tailscale serve --bg 8080
```

Mở địa chỉ `https://...ts.net` được in ra, đăng nhập bằng tên user Ubuntu và mật khẩu đã đặt.

## Vận hành

| Việc | Lệnh |
|---|---|
| Trạng thái | `systemctl --user status skylite` |
| Xem log | `journalctl --user -u skylite -f` |
| Khởi động lại (**đóng mọi ứng dụng đang mở**) | `systemctl --user restart skylite` |
| Đổi mật khẩu | Sửa `~/.config/selkies/password`, rồi khởi động lại |
| Đổi cổng, chất lượng hình | Sửa `~/.config/skylite/env`, rồi khởi động lại |
| Nâng cấp Selkies | `SELKIES_VERSION=x.y.z ./install.sh`, rồi khởi động lại |

Đóng tab trình duyệt không đóng ứng dụng trên VM.

## Gỡ

```bash
systemctl --user disable --now skylite
rm -r ~/.config/systemd/user/skylite.service ~/.config/skylite ~/.config/selkies ~/.local/share/skylite
sudo tailscale serve reset   # xóa mọi cấu hình serve trên máy
```

Các gói apt (XFCE...) và chế độ linger được giữ lại; tắt linger bằng `sudo loginctl disable-linger "$USER"`.
