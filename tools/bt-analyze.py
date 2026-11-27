#!/usr/bin/env python3
"""btmon の記録から Bluetooth 送信の速度と滞留時間を集計する。

使い方:  bt-analyze.py 記録.snoop [記録2.snoop ...]

見る値:
  kbit/s      実際に電波に乗せられた速度 (音質を落とさない SBC には約 270 kbit/s 必要)
  queue ms    パケットをチップに渡してから相手に届くまでの時間 (= 送信待ちの列での遅延)
  outstanding チップ内で送信待ちになっているパケット数 (上限 8)
"""
import collections
import re
import statistics
import subprocess
import sys

RE_TX = re.compile(r"^< ACL Data TX: Handle (\d+) flags (0x\w+) dlen (\d+)\s+#\d+ \[hci\d+\] ([\d.]+)")
RE_EV = re.compile(r"^> HCI Event: Number of Completed Packets.*\[hci\d+\] ([\d.]+)")
RE_CNT = re.compile(r"^\s+Count: (\d+)")


def analyze(path):
    text = subprocess.run(["btmon", "-r", path], capture_output=True, text=True, errors="replace").stdout
    tx, done, cur = [], [], None
    for line in text.split("\n"):
        m = RE_TX.match(line)
        if m:
            tx.append((float(m.group(4)), int(m.group(3))))
            cur = None
            continue
        m = RE_EV.match(line)
        if m:
            cur = float(m.group(1))
            continue
        m = RE_CNT.match(line)
        if m and cur is not None:
            done.append((cur, int(m.group(1))))
            cur = None

    print("== %s" % path)
    if len(tx) < 10:
        print("   送信パケットがほとんどありません (転送中ではなかった?)  packets=%d" % len(tx))
        return

    span = tx[-1][0] - tx[0][0]
    total = sum(d for _, d in tx)
    print("   %.1f 秒  %d パケット (%.1f/s)  平均 %.1f kbit/s  サイズ中央値 %d B"
          % (span, len(tx), len(tx) / span, total * 8 / span / 1000, statistics.median(d for _, d in tx)))

    # 送信と完了通知を順番に突き合わせて、1 パケットごとの滞留時間を出す
    queue, lat, outstanding = collections.deque(), [], []
    events = sorted([(t, 0, d) for t, d in tx] + [(t, 1, c) for t, c in done])
    for t, kind, value in events:
        if kind == 0:
            queue.append(t)
            outstanding.append(len(queue))
        else:
            for _ in range(value):
                if queue:
                    lat.append(t - queue.popleft())
    if lat:
        s = sorted(lat)
        print("   queue ms: 中央値 %.0f  90%% %.0f  99%% %.0f  最大 %.0f"
              % (s[len(s) // 2] * 1000, s[int(len(s) * 0.9)] * 1000, s[int(len(s) * 0.99)] * 1000, s[-1] * 1000))
    print("   outstanding: 平均 %.1f  最大 %d" % (statistics.mean(outstanding), max(outstanding)))

    times = [t for t, _ in done]
    gaps = sorted((b - a) * 1000 for a, b in zip(times, times[1:]))
    if gaps:
        print("   送信停止 (完了通知の間隔): 最大 %.0f ms、100ms 超 %d 回、200ms 超 %d 回"
              % (gaps[-1], sum(1 for g in gaps if g > 100), sum(1 for g in gaps if g > 200)))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    for p in sys.argv[1:]:
        analyze(p)
