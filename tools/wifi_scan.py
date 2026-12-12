# Thonnyで開いて ▶ 実行（Picoには保存しなくてOK）
import network, rp2, time
rp2.country("JP")
w = network.WLAN(network.STA_IF)
w.active(True)
time.sleep(1)
for ssid, bssid, ch, rssi, sec, hidden in sorted(w.scan(), key=lambda n: -n[3]):
    print("{:<32} ch={:>2} 電波={}dBm".format(ssid.decode() or "(非公開)", ch, rssi))
