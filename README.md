# CardputerZero BT Transmitter

M5Stack CardputerZero を Bluetooth トランスミッターにするアプリです。
本体をゲーム機や PC の USB 端子につなぐと USB ヘッドホンとして認識され、その音を Bluetooth イヤホンへ飛ばします。
Bluetooth イヤホンを直接つなげない PS5 などで使えます。
ランチャーに「BT Transmitter」として登録され、起動している間だけトランスミッターとして動きます。

> **動作確認の状況**
> - 実機: 公式イメージ (Debian 13 / カーネル 6.18.39、PipeWire 1.4.2 / WirePlumber 0.5.8)
> - 確認済みの接続先: PS5、Windows PC (USB スピーカーとして表示)
> - 確認済みのイヤホン: Nothing Ear (SBC で接続)
> - 分かったこと: **Wi-Fi がつながっていると遅延が大きくなる** (下の「遅延と Wi-Fi」参照)
> - 未確認: 長時間使ったときの安定性、音量が接続先とイヤホンのどちら側で効くか、
>   接続先からの給電で充電されるか、遅延の実測値 (ミリ秒)、aptX 系コーデックでの動作

## 仕組み

```
ゲーム機 / PC ──USB──▶ CardputerZero ──Bluetooth──▶ イヤホン
               (USB ヘッドホンに見える)   (aptX LL / FastStream / aptX / SBC)
```

アプリ「BT Transmitter」を起動すると:

1. 本体を USB オーディオデバイス (UAC1, 48kHz/16bit ステレオ) として接続先に見せる
2. 接続先に認識されたらイヤホンへ接続し、対応していれば低遅延コーデックを選ぶ
3. PipeWire の `pw-loopback` が USB 入力を BT 出力へ流す (機器間のクロックずれは PipeWire が補正)

アプリを終了すると、転送を止め、イヤホンを切断し、USB オーディオ化を解除して元の状態に戻ります。
ランチャーの長押しで強制終了された場合も、裏で動く後始末プロセスが同じ片付けを行います。

## アプリ画面

```
== BT トランスミッター ==
USB     : 接続中
イヤホン: Nothing Ear (接続中)
コーデック: sbc
Wi-Fi   : オン (遅延が増える)
状態    : 転送中
送信 193kbit/s 待ち26回 調整6回 → 詰まり

p:ペア r:再接続 w:Wi-Fi m:計測 d:表示 q:終了
```

| キー | 動作 |
|---|---|
| `p` | イヤホンをスキャンしてペアリング・登録する |
| `r` | USB オーディオ化と転送をやり直す |
| `w` | Wi-Fi を切る / 入れる。切ると遅延が小さくなる (終了時に自動で戻る) |
| `m` | Bluetooth 送信の詰まりを 10 秒間計測して表示する (下の「計測の読み方」) |
| `d` / スペース | 表示をスペクトラムアナライザーに切り替える (下の「スペクトラムアナライザー」) |
| `q` / `ESC` | 終了してランチャーに戻る |

## スペクトラムアナライザー

状態画面で `d` (またはスペース) を押すと、転送中の音を 1990 年代のカーオーディオの FL 管表示風に表示します。
濃い紫の背景に、青白い細かい段のバー、赤いピークの点、ドット文字、という当時の定番の見た目です。

![スペクトラムアナライザー表示 (実機の画面)](docs/spectrum.png)

- バーは 50Hz〜16kHz を 20 本、24 段で表示します。ピークはしばらく保持してから落ちます。
- 左上に状態 (`BT AUDIO` / `NO USB` / `NO PHONES` など)、右上にコーデック名が出ます。
- 表示中は、`q` / `ESC` でアプリを終了、それ以外のキーで状態画面に戻ります。
- バーの高さは音量に合わせて自動で調整します (小さい音でも大きい音でもバーが動くようにするため)。
- 表示の更新は毎秒 15 回です。環境変数 `BTTX_SPECTRUM_FPS` (5〜30) で変えられます。

仕組み:

- 音は、転送中の USB 入力を `pw-record` でもう 1 本取り出して表示に使います。イヤホンへ送る音には手を加えません。
- 画面は、端末の文字ではなく画面 (`/dev/fb0`) に直接描きます (端末の文字色では紫の背景などを出せないため)。
  ランチャーは変化した部分だけを描き直すので、端末を空にして表示領域を借り、終了時に元の画面へ戻します。
  上端の時計や電池の表示には触りません。
- 画面に直接描けない環境 (`/dev/fb0` を開けない、320x170・16bit 色でない) では、端末の文字による簡易表示に
  自動で切り替わります。環境変数 `BTTX_SPECTRUM_TEXT=1` で、常に簡易表示にもできます。

## 遅延と Wi-Fi

本体の無線チップ (BCM43439) は、Wi-Fi と Bluetooth で 2.4GHz の無線を共用しています。
Wi-Fi は通信していなくても、接続を保っているだけで Bluetooth の送信時間を削ります。

実測 (Wi-Fi 接続中、Windows PC から SBC で転送):

| 項目 | 値 |
|---|---|
| Bluetooth の実効送信速度 | 平均 約 200 kbit/s (音質を落とさない SBC には約 270 必要) |
| 送信待ちの列での滞留 | 中央値 128ms、最大 660ms |
| 送信の停止 | 最大 353ms、100ms 超が 30 秒に 36 回 |

送りきれないデータが送信待ちの列に溜まり、その分がイヤホン自体の遅延に上乗せされます。
PipeWire は詰まりを検知して音質 (ビットプール) を下げるので、音質も落ちます。
Wi-Fi を切ると詰まりは解消します (下の「計測の読み方」に実測値)。

対策は **転送中は Wi-Fi を切る** ことです。

- アプリ画面で `w` を押すと Wi-Fi を切ります。もう一度押すと入ります。
- 毎回自動で切りたい場合は、`/etc/bttx.conf` で `WIFI_OFF_ON_START=1` にします。
- Wi-Fi を切っている間は、SSH など本体へのネットワーク接続は使えません。
- アプリが切った Wi-Fi は必ず戻します。終了時 (強制終了を含む) に戻し、切ったまま電源が落ちた場合も
  次回の起動時に戻します。本体の Settings → Wi-Fi からも手動で戻せます。
- `m` で計測すると、切る前後の違いを数字で確かめられます (記録は `~/.cache/bttx/measure.log`)。

### 計測の読み方

`m` を押すと `送信 193kbit/s 待ち26回 調整6回 → 詰まり` のように表示されます。

| 項目 | 意味 |
|---|---|
| 送信 | 10 秒間に実際に電波へ送り出せた速度。詰まると音質を下げるので小さくなる |
| 待ち | 送ろうとしたが送信バッファが満杯だった回数 |
| 調整 | 詰まりを受けて音質 (ビットプール) を下げた回数 |
| 判定 | 待ちも調整も 0 なら「良好」、1 回でもあれば「詰まり」 |

実測例 (Nothing Ear / SBC、PC から転送、各 10〜15 秒):

| Wi-Fi | 送信 | 待ち | 調整 | ビットプール | 判定 |
|---|---|---|---|---|---|
| オン | 141〜193 kbit/s | 10〜26 回 | 4〜6 回 | 18〜20 まで低下 | 詰まり |
| オフ | 282 kbit/s | 0 回 | 0 回 | 低下なし (上限 39 のまま) | 良好 |

Wi-Fi を切ると送信の詰まりは解消し、音質も上限まで戻ります。
それでも残る遅延は、SBC の符号化とイヤホン内部のバッファによるもので、本体側の設定では縮められません
(「低遅延コーデックについて」参照)。

## 必要なもの

- CardputerZero (公式イメージ。ランチャー APPLaunch と `apt` が使えること)
- 本体が Wi-Fi でインターネットにつながること (パッケージの取得に必要)
- Bluetooth イヤホン
- データ通信対応の USB-C ケーブル

## 手順

### 1. ファイルを本体に送る

PC でこのリポジトリを取得し、SSH で本体に送ります。`USER` と `HOST` は自分の環境に合わせてください。

```bash
git clone https://github.com/HumanOffDuty/cardputerzero-bt-transmitter.git
scp -r cardputerzero-bt-transmitter USER@HOST:bttx
```

### 2. 事前チェック (何も変更しません)

本体の CLI アプリ、または SSH で:

```bash
cd ~/bttx
bash bin/bttx-doctor
```

`[ NG ]` が出た項目を控えておきます。特に「UDC」と「usb_f_uac1」の行が重要です。

### 3. インストール

```bash
sudo bash install.sh
sudo reboot
```

インストーラが行うこと:

- パッケージの導入: `bluez` `pipewire` `pipewire-bin` `wireplumber` `libspa-0.2-bluetooth` `dbus-user-session` `jq` `sudo` `python3`
- ランチャーへの登録: `/usr/share/APPLaunch/applications/bttx.desktop`
- Bluetooth 音声設定の変更 (下の「制限と注意」参照)
- `sudo` を実行したユーザーを `bluetooth` `audio` グループに追加
- そのユーザーが `bttx-gadget` だけをパスワードなしで sudo 実行できる設定を `/etc/sudoers.d/bttx` に追加
  (USB オーディオ化に root 権限が必要なため。標準アプリの NFC や LoRa と同じ方式)

公式イメージでは USB デバイスモードが最初から有効なので、通常は次の操作は不要です。
手順 2 で UDC が NG だった場合だけ、スイッチを Slave 側にして再起動 → それでも NG なら:

```bash
sudo bash install.sh --enable-dwc2
sudo reboot
```

これは `config.txt` に `dtoverlay=dwc2,dr_mode=peripheral` を追記します。デバイスモード固定になるため、
USB-A / 左 USB-C / 有線 LAN が使えなくなる可能性があります (`uninstall.sh` で元に戻せます)。

### 4. 使う

1. 本体左側面の USB スイッチを **Slave 側** (ADB 接続のときと同じ向き) にする
2. Settings → Developer → **ADB をオフ** にする (USB のデバイス機能を取り合うため)
3. **右側の USB-C** を接続先 (PS5 や PC) の USB 端子につなぐ
4. ランチャーで **「BT Transmitter」** を起動する
5. 初回だけ: イヤホンをペアリングモードにして `p` キー → 一覧から番号を選ぶ
6. 接続先で音声の出力先を選ぶ
   - PS5: 設定 → サウンド → 音声出力 → 出力機器 で USB ヘッドホン (CardputerZero BT Audio) を選ぶ
   - Windows: サウンド設定の出力に USB スピーカーとして出る

2 回目以降は、接続先につないでアプリを起動し、イヤホンの電源を入れるだけです。

## 低遅延コーデックについて

| コーデック | 遅延の目安 | 条件 |
|---|---|---|
| aptX LL | 小 (40ms 前後と言われる) | イヤホンが aptX LL 対応であること |
| FastStream | 小 | イヤホンが FastStream 対応であること |
| aptX | 中 | イヤホンが aptX 対応であること |
| SBC | 中〜大 | すべてのイヤホンで使える |

- どれが使われるかは**イヤホン側の対応**で決まり、アプリ画面の「コーデック」に表示されます。
- Nothing Ear / AirPods など aptX 系に非対応の機種では SBC になります。
  Nothing Ear は Nothing X アプリの低遅延モードをオンにしておくと改善する可能性があります (未確認)。
- 遅延の数値は一般に言われている目安で、この構成での実測ではありません。USB 受信と転送のぶん (設定値で 20ms 前後) が上乗せされます。
- aptX Adaptive は使えません (公開実装がないため)。LE Audio (LC3) は、本体のチップは Bluetooth 5.2 相当で
  PipeWire にも LC3 プラグインがありますが、この構成では試しておらず、設定でも無効にしています。
- 優先順は `/etc/bttx.conf` の `LOW_LATENCY_CODECS` で変えられます。

## 設定 (`/etc/bttx.conf`)

| 項目 | 既定 | 意味 |
|---|---|---|
| `BT_MAC` | (空) | 接続するイヤホン。アプリの `p` キーで登録した場合は `~/.config/bttx/bttx.conf` に書かれ、そちらが優先される |
| `WIFI_OFF_ON_START` | `0` | アプリの起動時に Wi-Fi を自動で切る (終了時に戻す) |
| `LOW_LATENCY_CODECS` | `aptx_ll faststream` | 対応していれば優先するコーデック |
| `LATENCY_MS` | `20` | 転送の目標レイテンシ。音切れするなら 40 などに上げる |
| `REQUIRE_USB_HOST` | `1` | 接続先に認識されている間だけ接続・転送する |
| `DISCONNECT_ON_UNPLUG` | `1` | USB が抜かれたらイヤホンを切断する (常駐モード用。アプリは終了時に必ず切断) |
| `UAC_MIC` | `0` | マイク方向も公開する (無音)。接続先が認識しないときの切り分け用 |
| `UAC_HOST_VOLUME` | (空) | 接続先に音量制御を公開するか |

変更はアプリの `r` キー (または再起動) で反映されます。

## うまくいかないとき

まず一般ユーザーで `bttx-doctor` を実行します。環境の状態に加えて、アプリの状態と転送ログの末尾も表示されます。

| 画面の表示・症状 | 確認すること |
|---|---|
| `USB デバイスモードが無効です` | スイッチを Slave にして再起動。だめなら `--enable-dwc2` |
| `USB が他の機能で使用中です` | Settings → Developer → ADB をオフ |
| `カーネルが USB オーディオ化に対応していません` | カーネルに `usb_f_uac1` が無い。カーネル側の対応が必要 |
| `sudo の許可がありません` | `sudo bash install.sh` をやり直す |
| USB が「未接続」のまま | スイッチの向き、ケーブル (データ対応か)、右側の USB-C か。`USB_MAX_SPEED="full-speed"` や `UAC_MIC=1` を試す |
| `イヤホンに接続できません` | イヤホンがスマホなど他の機器につながっていると、本体からの接続を受け付けないことがある。スマホの Bluetooth を切るか、イヤホンのマルチポイント (Nothing Ear なら Nothing X アプリの「デュアル接続」) をオンにする。数秒おきに自動で再試行するので、そのまま待てばつながる |
| ペアリングに失敗する | イヤホンがペアリングモードになっているか (Nothing Ear はケースに入れてフタを開け、ケースのボタンを長押し)。失敗時は理由が表示される |
| USB が「未接続」のまま (ハブや有線 LAN が動いている) | スイッチが Host 側。Slave 側に切り替える |
| `BT 出力が見つかりません` | `wpctl status` に Bluetooth の Sink が出るか。`systemctl --user restart wireplumber` |
| `USB 入力が見つかりません` | `wpctl status` の Sources に USB ガジェットが出るか。名前が分かれば `USB_SOURCE_NODE` に指定 |
| ランチャーに「BT Transmitter」が出ない | `ls /usr/share/APPLaunch/applications/`、`systemctl --user restart APPLaunch.service` |
| 音が遅れる・だんだん遅れが増える・音質が悪い | `w` で Wi-Fi を切る (上の「遅延と Wi-Fi」)。`m` で詰まりを計測できる |
| 音が途切れる | `w` で Wi-Fi を切る。それでも途切れるなら `LATENCY_MS` を上げる |
| 起動時に Wi-Fi がつながらない (アプリとは無関係に) | まれに Wi-Fi チップのファームウェア読み込みが起動時に失敗することがある (`journalctl -k` に `Downloaded RAM image is corrupted`)。再起動で直る |

## 制限と注意

- **マイクは非対応です。** PS5 のボイスチャットではコントローラー側のマイクを使ってください。
- **本体全体の Bluetooth 音声設定を変えます。** 送信専用になり、使うコーデックを 4 種類に絞ります
  (`wireplumber/` の設定ファイル参照)。本体を Bluetooth スピーカーとして使う機能などは動かなくなります。
- **PipeWire を導入します。** ランチャーや他のアプリの音の出方に影響する可能性があります (未確認)。
- アプリ起動中は ADB を使えません。Slave モード中は USB-A / 左 USB-C / 有線 LAN も使えません。
- 接続先からの給電で本体が充電されるかは未確認です。
- 音量は接続先とイヤホンのどちら側で効くか未確認です。

## 常駐モード (任意)

アプリを起動しなくても、本体の電源が入っていれば常にトランスミッターとして動かす方式です。

```bash
sudo bash install.sh --always-on
```

- 起動時から USB オーディオ化するため、**ADB は常に使えなくなります**。
- 接続先に認識されている間だけイヤホンに接続し、抜かれると切断します。
- この状態でアプリを起動すると、状態表示とペアリングだけを行います (終了しても転送は止まりません)。
- ログ: `journalctl --user -u bttx-forward -f`
- アプリ方式に戻すには `sudo bash install.sh` を実行し直します。

## アンインストール

```bash
sudo bash uninstall.sh
sudo reboot
```

パッケージ、`/etc/bttx.conf`、`~/.config/bttx`、ペアリング情報は残ります。

## ファイル構成

| ファイル | 役割 |
|---|---|
| `install.sh` / `uninstall.sh` | 導入と削除 |
| `bttx.conf` | 設定 (→ `/etc/bttx.conf`) |
| `launcher/bttx.desktop` | ランチャーへの登録情報 |
| `bin/bttx-app` | ランチャーから起動するアプリ画面。USB 化と転送の開始・停止を管理 |
| `bin/bttx-gadget` | USB オーディオデバイス化 (root) |
| `bin/bttx-forward` | BT 接続・コーデック選択・転送ループ |
| `bin/bttx-pair` | イヤホンのペアリングと登録 |
| `bin/bttx-doctor` | 環境チェック |
| `bin/bttx-measure` | Bluetooth 送信の詰まりを数える (アプリの `m` キー) |
| `bin/bttx-spectrum` | スペクトラムアナライザー表示 (アプリの `d` キー。Python 標準ライブラリのみ、画面に直接描く) |
| `tools/bt-analyze.py` | `btmon` の記録から送信速度と滞留時間を集計する (調査用) |
| `systemd/` | 常駐モード用ユニットと、Wi-Fi を戻す保険 (`bttx-wifi-restore`) |
| `wireplumber/` | Bluetooth 設定 (WirePlumber 0.5 用 `.conf` / 0.4 用 `.lua`) |

## 開発モード

```bash
sudo bash install.sh --no-apt --dev
```

一般ユーザーで動くスクリプト (`bttx-app` `bttx-forward` `bttx-pair` `bttx-measure` `bttx-spectrum` `bttx-doctor`) を、
コピーではなくこのフォルダへのリンクとして登録します。フォルダ内のファイルを書き換えるだけで反映されるので、
調整のたびに再インストールする必要がなくなります。root で動く `bttx-gadget` だけは常にコピーです
(パスワードなしで root 実行できるファイルを、一般ユーザーが書き換えられないようにするため)。

## ライセンス

MIT License ([LICENSE](LICENSE))
