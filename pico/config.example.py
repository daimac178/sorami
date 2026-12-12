# config.py の見本。このファイルを config.py という名前でコピーしてから値を書き換えてください（config.py はGitHubに上げません）
WIFI_SSID = "your-ssid"          # 2.4GHz帯のSSID
WIFI_PASSWORD = "your-password"
COUNTRY = "JP"                   # Wi-Fiの国コード

SUPABASE_URL = "https://xxxxxxxx.supabase.co"
SUPABASE_KEY = "sb_publishable_xxxxxxxx"   # Publishable key（旧anon keyでも可）

DEVICE_ID = "pico-1"             # 複数台置く場合に区別するための名前

POST_INTERVAL_S = 60             # Supabaseへ送る間隔（秒）。この間の測定値を平均して送信
TEMP_OFFSET_C = 4.0              # 自己発熱の補正値（工場出荷値4.0℃）。実温度より高い分を足して調整
ALTITUDE_M = 20                  # 設置場所の標高（m）。長岡京市付近なら20〜50程度

I2C_SDA = 4                      # GP4
I2C_SCL = 5                      # GP5
