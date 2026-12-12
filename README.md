# sorami（空気を見る）

Raspberry Pi Pico 2 WH と SCD41 センサーで、部屋の **温度・湿度・CO2濃度** を測り、Supabase に記録してWebページで表示するプロジェクトです。

```
SCD41 ──I2C── Pico 2 WH ──Wi-Fi──> Supabase ──> Webページ（GitHub Pages）
```

## フォルダ構成

| フォルダ | 中身 |
|---|---|
| `pico/` | Picoに書き込むプログラム（`main.py`, `scd4x.py`, `config.example.py`） |
| `docs/` | 表示用Webページ（`index.html`）。GitHub Pagesでここを公開 |
| `supabase/` | テーブル作成用SQL（`schema.sql`）、通知用SQL（`notify.sql`、`cron.sql`） |
| `tools/` | 動作確認用（`wifi_scan.py`：Picoから見えるWi-Fiの一覧） |

## 部品

- Raspberry Pi Pico 2 WH
- SCD41 センサー基板（Qwiic / STEMMA QT 端子付きが便利）
- Qwiic → メスジャンパーケーブル（またはメス-メスのジャンパー線4本）
- micro-USBケーブル、USB電源

## 配線

| Pico 2 WH | SCD41 |
|---|---|
| 36番ピン 3V3(OUT) | VDD / VIN |
| 38番ピン GND | GND |
| 6番ピン GP4 | SDA |
| 7番ピン GP5 | SCL |

## セットアップ

### 1. Supabase
1. プロジェクトを作成
2. SQL Editor で `supabase/schema.sql` を実行（何度実行してもOK）
3. Project URL と Publishable key を控える

### 2. Pico
1. Thonny で Pico 2 W に MicroPython をインストール
2. `pico/config.example.py` をコピーして `config.py` という名前にし、Wi-Fi と Supabase の値を書き換える
3. `config.py` → `scd4x.py` → `main.py` の順に Thonny で Pico に保存
4. ▶ で実行し、`CO2 xxx ppm / xx.x ℃ / xx.x %` が表示されればOK

### 3. Webページ
1. `docs/index.html` の `SUPABASE_KEY` に Publishable key を入れる
2. GitHub の Settings → Pages で
   - Source：**Deploy from a branch**
   - Branch：**main** / フォルダ **/docs**
3. 数分後 `https://daimac178.github.io/sorami/` で表示される

### 4. 通知（任意）
1. SQL Editor で `supabase/notify.sql` を実行（何度実行してもOK）
2. 最後に表示されるトピック名（`sorami-xxxxxxxx`）を、iPhoneの **ntfy** アプリで購読
3. Webページ下部の「通知の設定」で基準値を変更して保存
   - 例：CO2 1200ppm超え、湿度 40%未満で通知
   - 空欄にした項目は通知しない
   - 元に戻ったときの通知、再通知までの間隔も設定可能

4. 続けて SQL Editor で `supabase/cron.sql` を実行すると、次の2つが5分ごとに自動チェックされます
   - **停止検知**：データが指定分数（初期値10分）届かないと通知、再開したら通知
   - **朝のまとめ**：指定時刻（初期値7時）に、過去◯時間（初期値9時間）のCO2・室温・湿度をまとめて通知

トピック名を知っている人は通知を受け取れてしまうので、人に教えないでください。

## 注意

- `pico/config.py` は `.gitignore` で除外しているため GitHub には上がりません。Wi-Fiのパスワードを含むので、手動でも上げないでください。
- `index.html` の Publishable key は公開されても良い種類のキーです。**Secret key（`sb_secret_...`）は絶対に入れないでください。**
- 公開URLを知っている人は誰でもデータを見られます。
- 温度が高めに出る場合は `config.py` の `TEMP_OFFSET_C` を増やして調整します。

## トラブル時（Thonnyのシェル表示）

| 表示 | 原因 |
|---|---|
| SCD41が見つかりません | 配線（特にSDA/SCLの逆、3V3の接続） |
| Wi-Fi接続タイムアウト status=-3 | パスワード違い |
| Wi-Fi接続タイムアウト status=-2 | SSIDが見つからない（5GHz専用・名前違い） |
| 送信エラー: 401 | Supabaseのキーが違う |
| 送信エラー: 404 | `schema.sql` 未実行、またはURL違い |
