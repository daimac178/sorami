# SCD40 / SCD41 用 最小 MicroPython ドライバ（I2C, アドレス 0x62）
import time
from micropython import const

_ADDR = const(0x62)


def _crc(data):
    crc = 0xFF
    for b in data:
        crc ^= b
        for _ in range(8):
            crc = ((crc << 1) ^ 0x31) & 0xFF if crc & 0x80 else (crc << 1) & 0xFF
    return crc


class SCD4X:
    def __init__(self, i2c, addr=_ADDR):
        self.i2c = i2c
        self.addr = addr

    def _cmd(self, cmd, delay_ms=1):
        self.i2c.writeto(self.addr, bytes([cmd >> 8, cmd & 0xFF]))
        time.sleep_ms(delay_ms)

    def _write_word(self, cmd, value, delay_ms=1):
        w = bytes([(value >> 8) & 0xFF, value & 0xFF])
        self.i2c.writeto(self.addr, bytes([cmd >> 8, cmd & 0xFF]) + w + bytes([_crc(w)]))
        time.sleep_ms(delay_ms)

    def _read_words(self, cmd, n, delay_ms=1):
        self._cmd(cmd, delay_ms)
        buf = self.i2c.readfrom(self.addr, n * 3)
        out = []
        for i in range(n):
            chunk = buf[i * 3:i * 3 + 2]
            if _crc(chunk) != buf[i * 3 + 2]:
                raise OSError("SCD4x CRC error")
            out.append((chunk[0] << 8) | chunk[1])
        return out

    # --- 測定の開始・停止 ---
    def start(self):
        self._cmd(0x21B1)          # start_periodic_measurement（5秒ごと）

    def stop(self):
        self._cmd(0x3F86, 500)     # stop_periodic_measurement

    # --- 設定（測定停止中のみ実行可） ---
    def set_temperature_offset(self, celsius):
        self._write_word(0x241D, int(celsius * 65535 / 175))

    def set_altitude(self, meters):
        self._write_word(0x2427, int(meters))

    def serial_number(self):
        w = self._read_words(0x3682, 3)
        return (w[0] << 32) | (w[1] << 16) | w[2]

    # --- 読み取り ---
    def data_ready(self):
        return (self._read_words(0xE4B8, 1)[0] & 0x07FF) != 0

    def read(self):
        """(co2[ppm], 温度[℃], 湿度[%RH]) を返す"""
        co2, t, rh = self._read_words(0xEC05, 3)
        return co2, -45 + 175 * t / 65535, 100 * rh / 65535
