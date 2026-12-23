#!/usr/bin/env bash
# Makes the Skylite desktop look better, XFCE or KDE Plasma. Applies live, without
# closing apps.
#   ./theme.sh            dark
#   ./theme.sh --light    light
#   ./theme.sh --reset    back to the desktop's defaults
set -euo pipefail

die() { printf '\nLỗi: %s\n' "$*" >&2; exit 1; }

mode="${1:---dark}"
case "$mode" in --dark|--light|--reset) ;; *) die "Dùng: ./theme.sh [--dark|--light|--reset]" ;; esac
[ "$(id -u)" -ne 0 ] || die "Chạy bằng user đã cài desktop, không dùng root hay sudo."

# The desktop has a session bus of its own, which a shell over SSH does not know.
desktop=xfce
pid="$(pgrep -o -u "$(id -u)" -x xfce4-session || true)"
if [ -z "$pid" ] && pid="$(pgrep -o -u "$(id -u)" -x plasmashell)"; then desktop=plasma; fi
[ -n "$pid" ] || die "Desktop chưa chạy. Kiểm tra: systemctl --user status skylite"
while IFS= read -r -d '' var; do
  case "$var" in DISPLAY=*|XAUTHORITY=*|DBUS_*|XDG_*|QT_*|KDE_*) export "${var?}" ;; esac
done < "/proc/$pid/environ"

if [ "$desktop" = plasma ]; then
  case "$mode" in
    --dark) look=org.kde.breezedark.desktop ;;
    *) look=org.kde.breeze.desktop ;;
  esac
  if command -v plasma-apply-lookandfeel >/dev/null; then
    plasma-apply-lookandfeel -a "$look" >/dev/null
  else
    lookandfeeltool -a "$look"
  fi
  if [ "$mode" != --reset ]; then
    # The stock task bar pins Discover, which is not installed, as a blank icon.
    dbus-send --session --print-reply=literal --dest=org.kde.plasmashell /PlasmaShell \
      org.kde.PlasmaShell.evaluateScript string:'
        panels().forEach(function (panel) {
          panel.widgets("org.kde.plasma.icontasks").forEach(function (tasks) {
            tasks.currentConfigGroup = ["General"];
            tasks.writeConfig("launchers", ["applications:org.kde.konsole.desktop",
              "preferred://filemanager", "preferred://browser", "applications:systemsettings.desktop"]);
          });
        });' >/dev/null
  fi
  echo "Xong. Ứng dụng đang mở có thể cần mở lại để nhận giao diện mới."
  exit 0
fi

gtk_pkg=orchis-gtk-theme cursor_pkg=bibata-cursor-theme mono_pkg=fonts-jetbrains-mono
if [ "$mode" != --reset ]; then
  sudo apt-get update -qq
  # Ubuntu 22.04 lacks some of these, so each has a similar stand-in.
  has() { apt-cache show "$1" >/dev/null 2>&1; }
  has orchis-gtk-theme || gtk_pkg=materia-gtk-theme
  has bibata-cursor-theme || cursor_pkg=dmz-cursor-theme
  has fonts-jetbrains-mono || mono_pkg=fonts-firacode
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
    "$gtk_pkg" papirus-icon-theme "$cursor_pkg" \
    fonts-inter "$mono_pkg" fonts-noto-core fonts-noto-color-emoji \
    xfce4-whiskermenu-plugin librsvg2-common
fi

# set CHANNEL PROPERTY TYPE VALUE; with --reset, returns the property to its default.
set_prop() {
  if [ "$mode" = --reset ]; then
    xfconf-query -c "$1" -p "$2" -r 2>/dev/null || true
  else
    xfconf-query -c "$1" -p "$2" -n -t "$3" -s "$4"
  fi
}

# The panel's own values are not system defaults, so removing them would lose the
# menu button. --reset writes the stock ones back instead.
set_panel() { # PROPERTY TYPE VALUE STOCK_VALUE
  local value="$3"
  [ "$mode" != --reset ] || value="$4"
  xfconf-query -c xfce4-panel -p "$1" -n -t "$2" -s "$value"
}

if [ "$mode" = --light ]; then
  gtk=Orchis-Light icons=Papirus-Light cursor=Bibata-Modern-Classic dark_panel=false
  top=(0.62 0.76 0.90) bottom=(0.90 0.93 0.96)
else
  gtk=Orchis-Dark icons=Papirus-Dark cursor=Bibata-Modern-Ice dark_panel=true
  top=(0.10 0.16 0.25) bottom=(0.17 0.32 0.42)
fi
mono="JetBrains Mono"
[ "$mono_pkg" = fonts-jetbrains-mono ] || mono="Fira Code"
if [ "$gtk_pkg" = materia-gtk-theme ]; then
  if [ "$mode" = --light ]; then gtk=Materia-light; else gtk=Materia-dark; fi
fi
if [ "$cursor_pkg" = dmz-cursor-theme ]; then
  if [ "$mode" = --light ]; then cursor=DMZ-Black; else cursor=DMZ-White; fi
fi

set_prop xsettings /Net/ThemeName string "$gtk"
set_prop xsettings /Net/IconThemeName string "$icons"
set_prop xsettings /Gtk/CursorThemeName string "$cursor"
set_prop xsettings /Gtk/FontName string "Inter 10"
set_prop xsettings /Gtk/MonospaceFontName string "$mono 10"
set_prop xsettings /Xft/Antialias int 1
set_prop xsettings /Xft/Hinting int 1
set_prop xsettings /Xft/HintStyle string hintslight
set_prop xfwm4 /general/theme string "$gtk"
set_prop xfwm4 /general/title_font string "Inter Bold 10"

set_panel /panels/dark-mode bool "$dark_panel" true
set_panel /panels/panel-1/size uint 34 26
set_panel /panels/panel-1/icon-size uint 18 16
set_panel /panels/panel-2/size uint 52 48
set_panel /panels/panel-2/autohide-behavior uint 0 1
# Only replace the stock menu, so a rearranged panel is left alone.
menu="$(xfconf-query -c xfce4-panel -p /plugins/plugin-1 2>/dev/null || true)"
case "$menu" in applicationsmenu|whiskermenu) set_panel /plugins/plugin-1 string whiskermenu applicationsmenu ;; esac

# A plain gradient also streams sharper and lighter than a detailed picture.
xfconf-query -c xfce4-desktop -l 2>/dev/null | sed -n 's#^\(/backdrop/.*/workspace[0-9]*\)/.*#\1#p' | sort -u |
while read -r ws; do
  set_prop xfce4-desktop "$ws/image-style" int 0
  set_prop xfce4-desktop "$ws/color-style" int 2
  for side in rgba1 rgba2; do
    if [ "$side" = rgba1 ]; then c=("${top[@]}"); else c=("${bottom[@]}"); fi
    if [ "$mode" = --reset ]; then
      xfconf-query -c xfce4-desktop -p "$ws/$side" -r 2>/dev/null || true
    else
      xfconf-query -c xfce4-desktop -p "$ws/$side" -n -a \
        -t double -s "${c[0]}" -t double -s "${c[1]}" -t double -s "${c[2]}" -t double -s 1
    fi
  done
done

xfdesktop --reload >/dev/null 2>&1 || true
xfce4-panel --restart >/dev/null 2>&1 || true
echo "Xong. Ứng dụng đang mở có thể cần mở lại để nhận giao diện mới."
