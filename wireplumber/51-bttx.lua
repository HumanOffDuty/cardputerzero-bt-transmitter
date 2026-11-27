-- bttx: WirePlumber 0.4 系用の Bluetooth 設定
-- 配置先: /etc/wireplumber/bluetooth.lua.d/51-bttx.lua (install.sh が配置)
--
-- 注意: この設定は本体全体の Bluetooth 音声の挙動を変えます。
--   - 本機は「送信側 (A2DP ソース)」専用になり、通話用プロファイルは使いません
--   - 使うコーデックを遅延の小さいものに絞ります (LDAC / aptX HD などは無効)

bluez_monitor.properties["bluez5.roles"] = "[ a2dp_source ]"
bluez_monitor.properties["bluez5.codecs"] = "[ aptx_ll faststream aptx sbc ]"
bluez_monitor.properties["bluez5.hfphsp-backend"] = "none"

-- 画面にログインしていない常駐セッションでも Bluetooth を使えるようにする
bluez_monitor.properties["with-logind"] = false
