# sorami — Pico 2 W + SCD41 → Supabase 送信
import time
import gc
import json
import network
import machine
import rp2
from machine import Pin, I2C

import config
from scd4x import SCD4X

try:
    import urequests as requests
except ImportError:
    import requests

led = Pin("LED", Pin.OUT)

URL = config.SUPABASE_URL.rstrip("/") + "/rest/v1/readings"
HEADERS = {
    "apikey": config.SUPABASE_KEY,
    "Content-Type": "application/json",
    "Prefer": "return=minimal",
}
# 旧形式のanon key（JWT）の場合のみAuthorizationヘッダーも付ける
if config.SUPABASE_KEY.startswith("eyJ"):
    HEADERS["Authorization"] = "Bearer " + config.SUPABASE_KEY


WIFI_STATUS = {
    -3: "パスワード違い",
    -2: "SSIDが見つからない（5GHz専用・名前違い・電波が届かない）",
    -1: "接続失敗",
    0: "未接続",
    1: "接続中",
    2: "IPアドレス取得待ち",
}


def connect_wifi(timeout_s=30):
    rp2.country(getattr(config, "COUNTRY", "JP"))  # 日本の12・13chも使えるようにする
    wlan = network.WLAN(network.STA_IF)
    wlan.active(True)
    if wlan.isconnected():
        return wlan
    try:
        wlan.config(pm=0xA11140)  # 省電力モードを切って接続を安定させる
    except Exception:
        pass
    wlan.connect(config.WIFI_SSID, config.WIFI_PASSWORD)
    t0 = time.ticks_ms()
    while not wlan.isconnected():
        if time.ticks_diff(time.ticks_ms(), t0) > timeout_s * 1000:
            st = wlan.status()
            raise RuntimeError("Wi-Fi接続タイムアウト: status={} {}".format(st, WIFI_STATUS.get(st, "")))
        led.toggle()
        time.sleep_ms(250)
    led.off()
    print("Wi-Fi接続:", wlan.ifconfig()[0])
    return wlan


def post_reading(co2, temp, hum):
    body = json.dumps({
        "device_id": config.DEVICE_ID,
        "co2": co2,
        "temperature": round(temp, 2),
        "humidity": round(hum, 2),
    })
    r = requests.post(URL, data=body, headers=HEADERS)
    ok = r.status_code in (200, 201, 204)
    if not ok:
        print("送信エラー:", r.status_code, r.text)
    r.close()
    return ok


def setup_sensor():
    i2c = I2C(0, sda=Pin(config.I2C_SDA), scl=Pin(config.I2C_SCL), freq=100_000)
    if 0x62 not in i2c.scan():
        raise RuntimeError("SCD41が見つかりません。配線を確認してください")
    s = SCD4X(i2c)
    s.stop()                                  # 設定変更のため一度停止
    s.set_temperature_offset(config.TEMP_OFFSET_C)
    s.set_altitude(config.ALTITUDE_M)
    s.start()
    print("SCD41 開始（最初の値は約5秒後）")
    return s


def main():
    sensor = setup_sensor()
    wlan = connect_wifi()

    samples = []
    last_post = time.ticks_ms()
    fails = 0

    while True:
        try:
            if sensor.data_ready():
                co2, t, h = sensor.read()
                if co2 > 0:
                    samples.append((co2, t, h))
                    print("CO2 {} ppm / {:.1f} ℃ / {:.1f} %".format(co2, t, h))
        except OSError as e:
            print("センサー読み取りエラー:", e)

        now = time.ticks_ms()
        if samples and time.ticks_diff(now, last_post) >= config.POST_INTERVAL_S * 1000:
            n = len(samples)
            co2 = round(sum(s[0] for s in samples) / n)
            t = sum(s[1] for s in samples) / n
            h = sum(s[2] for s in samples) / n
            led.on()
            try:
                if not wlan.isconnected():
                    wlan = connect_wifi()
                ok = post_reading(co2, t, h)
            except Exception as e:
                print("送信失敗:", e)
                ok = False
            led.off()

            fails = 0 if ok else fails + 1
            if fails >= 5:
                print("送信が5回連続で失敗したため再起動します")
                time.sleep(2)
                machine.reset()

            samples = []
            last_post = now
            gc.collect()

        time.sleep(1)


try:
    main()
except Exception as e:
    print("致命的エラー:", e)
    time.sleep(10)
    machine.reset()
