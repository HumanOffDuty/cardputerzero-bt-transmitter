#!/usr/bin/env bash
# uninstall.sh — bttx を取り除く (CardputerZero 本体の上で実行)
#
#   sudo ./uninstall.sh              アプリ・サービス・スクリプト・設定変更を取り除く
#   sudo ./uninstall.sh --user NAME  転送サービスを動かしていたユーザーを指定
#
# 取り除かないもの: apt で入れたパッケージ、/etc/bttx.conf と ~/.config/bttx、ペアリング情報、
#                   ユーザーの linger 設定 (戻すには loginctl disable-linger NAME)
set -uo pipefail

TARGET_USER=${SUDO_USER:-}
while [ $# -gt 0 ]; do
  case "$1" in
    --user) shift; TARGET_USER=${1:-} ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "不明なオプション: $1" >&2; exit 2 ;;
  esac
  shift
done

[ "$(id -u)" = 0 ] || { echo "sudo ./uninstall.sh で実行してください" >&2; exit 1; }

msg() { echo "==> $*"; }

if [ -n "$TARGET_USER" ] && [ "$TARGET_USER" != root ] && id "$TARGET_USER" >/dev/null 2>&1; then
  uid=$(id -u "$TARGET_USER")
  if [ -S "/run/user/$uid/bus" ]; then
    msg "転送サービスを停止します ($TARGET_USER)"
    runuser -u "$TARGET_USER" -- env \
      XDG_RUNTIME_DIR="/run/user/$uid" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
      systemctl --user disable --now bttx-forward.service bttx-wifi-restore.service 2>/dev/null || true
    # アプリが Wi-Fi を切ったままなら戻しておく
    if [ -x /usr/local/bin/bttx-app ]; then
      runuser -u "$TARGET_USER" -- env \
        XDG_RUNTIME_DIR="/run/user/$uid" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
        /usr/local/bin/bttx-app --restore-wifi 2>/dev/null || true
    fi
  fi
fi

msg "USB ガジェットを停止します"
systemctl disable --now bttx-gadget.service 2>/dev/null || true
if [ -x /usr/local/sbin/bttx-gadget ]; then
  /usr/local/sbin/bttx-gadget stop 2>/dev/null || true
fi

msg "ファイルを削除します"
rm -f /etc/systemd/system/bttx-gadget.service \
      /etc/systemd/user/bttx-forward.service \
      /etc/systemd/user/bttx-wifi-restore.service \
      /usr/local/bin/bttx-measure \
      /usr/local/bin/bttx-spectrum \
      /usr/local/bin/bttx-media \
      /etc/udev/rules.d/90-bttx.rules \
      /usr/local/sbin/bttx-gadget \
      /usr/local/sbin/bttx-pair \
      /usr/local/bin/bttx-pair \
      /usr/local/bin/bttx-forward \
      /usr/local/bin/bttx-doctor \
      /usr/local/bin/bttx-app \
      /usr/share/APPLaunch/applications/bttx.desktop \
      /etc/sudoers.d/bttx \
      /etc/wireplumber/wireplumber.conf.d/90-bttx.conf \
      /etc/wireplumber/bluetooth.lua.d/51-bttx.lua
systemctl daemon-reload

for cfg in /boot/firmware/config.txt /boot/config.txt; do
  if [ -f "$cfg" ] && grep -q '^# >>> bttx' "$cfg"; then
    msg "$cfg から dwc2 の追記を取り除きます (再起動で反映)"
    sed -i '/^# >>> bttx/,/^# <<< bttx/d' "$cfg"
  fi
done

msg "完了。/etc/bttx.conf とペアリング情報は残してあります。"
echo "   Bluetooth 設定を元に戻すため、再起動するか WirePlumber を再起動してください。"
