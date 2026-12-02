#!/usr/bin/env bash
# install.sh — CardputerZero 本体の上で実行するインストーラ
#
#   sudo ./install.sh                  ランチャーのアプリ「BT Transmitter」として導入 (推奨)
#   sudo ./install.sh --always-on      アプリに加えて、起動時から常駐させる
#   sudo ./install.sh --enable-dwc2    USB デバイスモード (dwc2) も config.txt に追記する
#   sudo ./install.sh --user NAME      ランチャーと PipeWire を動かすユーザー (既定: sudo を実行したユーザー)
#   sudo ./install.sh --no-apt         パッケージのインストールを省く
#   sudo ./install.sh --dev            一般ユーザーで動くスクリプトを、コピーせずこのフォルダへのリンクにする
#                                      (このフォルダを書き換えるだけで反映される。開発・調整用)
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TARGET_USER=${SUDO_USER:-}
ENABLE_DWC2=0
ALWAYS_ON=0
DO_APT=1
DEV=0
LAUNCHER_DIR=/usr/share/APPLaunch/applications

msg()  { echo "==> $*"; }
warn() { echo "警告: $*" >&2; }
die()  { echo "エラー: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --enable-dwc2) ENABLE_DWC2=1 ;;
    --always-on)   ALWAYS_ON=1 ;;
    --no-apt)      DO_APT=0 ;;
    --dev)         DEV=1 ;;
    --user)        shift; TARGET_USER=${1:-} ;;
    -h|--help)     sed -n '2,10p' "$0"; exit 0 ;;
    *)             die "不明なオプション: $1" ;;
  esac
  shift
done

[ "$(id -u)" = 0 ] || die "sudo ./install.sh で実行してください"
if [ -z "$TARGET_USER" ] || [ "$TARGET_USER" = root ]; then
  die "ランチャーを動かしている一般ユーザーを --user NAME で指定してください"
fi
id "$TARGET_USER" >/dev/null 2>&1 || die "ユーザー '$TARGET_USER' が存在しません"
TARGET_UID=$(id -u "$TARGET_USER")

for f in bin/bttx-gadget bin/bttx-forward bin/bttx-pair bin/bttx-doctor bin/bttx-app \
         bin/bttx-measure bin/bttx-spectrum bin/bttx-media udev/90-bttx.rules \
         systemd/bttx-gadget.service systemd/bttx-forward.service \
         systemd/bttx-wifi-restore.service \
         wireplumber/90-bttx.conf wireplumber/51-bttx.lua \
         launcher/bttx.desktop bttx.conf; do
  [ -f "$HERE/$f" ] || die "$f が見つかりません (フォルダごと転送してください)"
done

run_user() {
  runuser -u "$TARGET_USER" -- env \
    XDG_RUNTIME_DIR="/run/user/$TARGET_UID" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$TARGET_UID/bus" "$@"
}

# ---------------------------------------------------------------
# 1. パッケージ
# ---------------------------------------------------------------
if [ "$DO_APT" = 1 ]; then
  command -v apt-get >/dev/null 2>&1 || die "apt-get がありません (Debian 系以外は --no-apt で手動インストール)"
  msg "パッケージをインストールします"
  apt-get update
  apt-get install -y bluez pipewire pipewire-bin wireplumber libspa-0.2-bluetooth \
                     dbus-user-session jq sudo python3
fi

if pgrep -x pulseaudio >/dev/null 2>&1; then
  warn "PulseAudio が動いています。PipeWire と Bluetooth を取り合うため、停止/削除が必要です。"
fi

# ---------------------------------------------------------------
# 2. スクリプトと設定
# ---------------------------------------------------------------
msg "スクリプトを配置します"
# Windows から転送したときに CRLF になっていても動くよう改行を直して配置する
put_file() {
  local mode=$1 src=$2 dst=$3
  sed 's/\r$//' "$src" > "$dst.tmp"
  install -m "$mode" "$dst.tmp" "$dst"
  rm -f "$dst.tmp"
}
# root で動く bttx-gadget は、必ず root 所有のコピーを置く (リンクにしない)。
# sudo でパスワードなしに実行できるファイルを、一般ユーザーが書き換えられては困るため。
put_file 755 "$HERE/bin/bttx-gadget"  /usr/local/sbin/bttx-gadget

# 一般ユーザーで動くスクリプト
for name in bttx-forward bttx-pair bttx-doctor bttx-app bttx-measure bttx-spectrum bttx-media; do
  rm -f "/usr/local/bin/$name"
  if [ "$DEV" = 1 ]; then
    chmod 755 "$HERE/bin/$name"
    ln -s "$HERE/bin/$name" "/usr/local/bin/$name"
  else
    put_file 755 "$HERE/bin/$name" "/usr/local/bin/$name"
  fi
done
if [ "$DEV" = 1 ]; then
  msg "開発モード: /usr/local/bin/bttx-* は $HERE/bin へのリンクです (bttx-gadget を除く)"
fi
rm -f /usr/local/sbin/bttx-pair   # 旧バージョンの配置場所

if [ -e /etc/bttx.conf ]; then
  msg "/etc/bttx.conf は既にあるので上書きしません"
else
  put_file 644 "$HERE/bttx.conf" /etc/bttx.conf
fi

mkdir -p /etc/systemd/user
put_file 644 "$HERE/systemd/bttx-gadget.service"  /etc/systemd/system/bttx-gadget.service
put_file 644 "$HERE/systemd/bttx-forward.service" /etc/systemd/user/bttx-forward.service
put_file 644 "$HERE/systemd/bttx-wifi-restore.service" /etc/systemd/user/bttx-wifi-restore.service

# USB メディアキー (/dev/hidgN) に input グループから書き込めるようにする
if [ -d /etc/udev/rules.d ]; then
  put_file 644 "$HERE/udev/90-bttx.rules" /etc/udev/rules.d/90-bttx.rules
  udevadm control --reload 2>/dev/null || true
fi

# ---------------------------------------------------------------
# 3. ランチャーへの登録
# ---------------------------------------------------------------
if [ -d "$LAUNCHER_DIR" ]; then
  put_file 644 "$HERE/launcher/bttx.desktop" "$LAUNCHER_DIR/bttx.desktop"
  msg "ランチャーにアプリ「BT Transmitter」を登録しました (数秒で一覧に出ます)"
else
  warn "$LAUNCHER_DIR がありません。ランチャーには登録していません。"
  warn "ターミナルから bttx-app を実行すれば同じ画面を使えます。"
fi

# ---------------------------------------------------------------
# 4. アプリが USB オーディオ化 (root 権限が必要) を行うための sudo 許可
# ---------------------------------------------------------------
# 「既にパスワードなしで sudo できるか」は判定しない。インストール直後はパスワード入力が
# 一時的に記憶されていて、判定が当てにならないため。対象を 1 本に絞った許可を常に追加する。
msg "'$TARGET_USER' が bttx-gadget だけをパスワードなしで実行できるよう sudo 設定を追加します"
tmp=$(mktemp)
printf '%s ALL=(root) NOPASSWD: /usr/local/sbin/bttx-gadget\n' "$TARGET_USER" > "$tmp"
if visudo -cf "$tmp" >/dev/null 2>&1; then
  install -m 440 "$tmp" /etc/sudoers.d/bttx
else
  warn "sudo 設定の検証に失敗したため追加しませんでした。アプリからの USB オーディオ化は動きません。"
fi
rm -f "$tmp"

# ---------------------------------------------------------------
# 5. WirePlumber の Bluetooth 設定 (バージョンで書式が違う)
# ---------------------------------------------------------------
wp_ver=$(dpkg-query -W -f='${Version}' wireplumber 2>/dev/null || true)
if [ -z "$wp_ver" ] && command -v wireplumber >/dev/null 2>&1; then
  wp_ver=$(wireplumber --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)
fi
case "$wp_ver" in
  "")
    warn "WirePlumber のバージョンを判定できません。Bluetooth 設定は配置しませんでした。"
    ;;
  0.4*)
    msg "WirePlumber $wp_ver (0.4 系) 用の設定を配置します"
    mkdir -p /etc/wireplumber/bluetooth.lua.d
    put_file 644 "$HERE/wireplumber/51-bttx.lua" /etc/wireplumber/bluetooth.lua.d/51-bttx.lua
    ;;
  *)
    msg "WirePlumber $wp_ver 用の設定を配置します"
    mkdir -p /etc/wireplumber/wireplumber.conf.d
    put_file 644 "$HERE/wireplumber/90-bttx.conf" /etc/wireplumber/wireplumber.conf.d/90-bttx.conf
    ;;
esac

# ---------------------------------------------------------------
# 6. USB デバイスモード (指定されたときだけ config.txt を変更)
# ---------------------------------------------------------------
if [ "$ENABLE_DWC2" = 1 ]; then
  cfg=/boot/firmware/config.txt
  [ -f "$cfg" ] || cfg=/boot/config.txt
  [ -f "$cfg" ] || die "config.txt が見つかりません"
  if grep -q '^# >>> bttx' "$cfg"; then
    msg "$cfg には設定済みです"
  else
    if [ ! -e "$cfg.bttx.bak" ]; then
      cp "$cfg" "$cfg.bttx.bak"
    fi
    printf '\n# >>> bttx\n[all]\ndtoverlay=dwc2,dr_mode=peripheral\n# <<< bttx\n' >> "$cfg"
    msg "$cfg に dwc2 (デバイスモード固定) を追記しました。元ファイル: $cfg.bttx.bak"
    warn "デバイスモード固定のため、Host 側 (USB-A / 左 USB-C / 有線 LAN) が使えなくなる可能性があります。"
    warn "戻すには sudo ./uninstall.sh を実行して再起動してください。反映には再起動が必要です。"
  fi
fi

# ---------------------------------------------------------------
# 7. ユーザーの権限とサービス
# ---------------------------------------------------------------
msg "ユーザー '$TARGET_USER' の権限とサービスを設定します"
for grp in bluetooth audio input; do
  if getent group "$grp" >/dev/null 2>&1; then
    usermod -aG "$grp" "$TARGET_USER"
  fi
done

# ログインしていなくてもユーザーのサービス (PipeWire) が動くようにする
loginctl enable-linger "$TARGET_USER"
systemctl daemon-reload

tries=15
while [ ! -S "/run/user/$TARGET_UID/bus" ] && [ "$tries" -gt 0 ]; do
  sleep 1
  tries=$((tries - 1))
done
have_user_bus=0
if [ -S "/run/user/$TARGET_UID/bus" ]; then
  have_user_bus=1
  run_user systemctl --user daemon-reload || true
  run_user systemctl --user enable --now pipewire.socket pipewire.service wireplumber.service \
    || warn "PipeWire のユーザーサービスを有効化できませんでした"
  run_user systemctl --user restart wireplumber.service || true
  # アプリが Wi-Fi を切ったまま電源が落ちた場合に、次回起動時に戻すための保険
  run_user systemctl --user enable bttx-wifi-restore.service \
    || warn "bttx-wifi-restore を有効化できませんでした"
else
  warn "ユーザーセッションに接続できませんでした。再起動してから使ってください。"
fi

if [ "$ALWAYS_ON" = 1 ]; then
  msg "常駐モードを有効にします (起動時から USB オーディオ化と転送を行う)"
  systemctl enable bttx-gadget.service
  if ! systemctl restart bttx-gadget.service; then
    warn "USB ガジェットを起動できませんでした (あとで bttx-doctor で確認してください)"
  fi
  if [ "$have_user_bus" = 1 ]; then
    run_user systemctl --user enable bttx-forward.service \
      || warn "bttx-forward を有効化できませんでした"
    run_user systemctl --user restart bttx-forward.service || true
  else
    warn "再起動後、'$TARGET_USER' で実行してください: systemctl --user enable --now bttx-forward.service"
  fi
else
  # アプリ方式: 常駐サービスは使わない (以前に有効化していたら止める)
  systemctl disable --now bttx-gadget.service >/dev/null 2>&1 || true
  if [ "$have_user_bus" = 1 ]; then
    run_user systemctl --user disable --now bttx-forward.service >/dev/null 2>&1 || true
  fi
fi

# ---------------------------------------------------------------
# 8. 結果
# ---------------------------------------------------------------
echo
msg "インストール完了"
echo "  グループ変更を反映するため、一度再起動してください: sudo reboot"
echo "  使い方:"
echo "    1. 左側面の USB スイッチを Slave 側にし、Settings → Developer → ADB をオフにする"
echo "    2. 右側の USB-C をゲーム機や PC につなぐ"
echo "    3. ランチャーで「BT Transmitter」を起動する (初回は p キーでイヤホンをペアリング)"
echo "    4. q キーで終了すると、イヤホンを切断して元の状態に戻る"
echo "  うまくいかないときは bttx-doctor の出力を確認してください。"
