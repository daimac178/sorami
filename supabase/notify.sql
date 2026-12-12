-- sorami 通知機能
-- Supabase の SQL Editor で、このファイルの中身をすべて貼り付けて Run（何度実行してもOK）
-- 最後に表示される ntfy_topic を、iPhoneの ntfy アプリで購読してください

create extension if not exists pg_net;

-- ===== 基準値（Webページから変更できる） =====
create table if not exists public.settings (
  id              int primary key default 1 check (id = 1),
  notify_enabled  boolean not null default true,
  notify_recovery boolean not null default true,   -- 元に戻ったときも通知する
  cooldown_min    int     not null default 30 check (cooldown_min between 0 and 1440),
  co2_max         int     default 1200 check (co2_max between 400 and 10000),
  hum_min         real    default 40   check (hum_min between 0 and 100),
  hum_max         real    default 70   check (hum_max between 0 and 100),
  temp_min        real    default null check (temp_min between -20 and 50),
  temp_max        real    default null check (temp_max between -20 and 50),
  updated_at      timestamptz not null default now()
);
insert into public.settings (id) values (1) on conflict (id) do nothing;

alter table public.settings enable row level security;
grant select, update on public.settings to anon;

drop policy if exists "settings read" on public.settings;
create policy "settings read" on public.settings for select to anon using (true);

drop policy if exists "settings update" on public.settings;
create policy "settings update" on public.settings for update to anon
  using (id = 1) with check (id = 1);

-- ===== 通知先（Webページからは見えない） =====
create table if not exists public.notify_secret (
  id         int primary key default 1 check (id = 1),
  ntfy_topic text not null
);
insert into public.notify_secret (id, ntfy_topic)
values (1, 'sorami-' || substr(md5(random()::text || clock_timestamp()::text), 1, 16))
on conflict (id) do nothing;
alter table public.notify_secret enable row level security;   -- ポリシーなし＝外部から読めない
revoke all on public.notify_secret from anon, authenticated;

-- ===== 通知状態（同じ通知を連発しないため） =====
create table if not exists public.alert_state (
  metric    text primary key,
  active    boolean not null default false,
  last_sent timestamptz
);
alter table public.alert_state enable row level security;
revoke all on public.alert_state from anon, authenticated;

-- ===== 1項目ぶんの判定と送信 =====
create or replace function public.sorami_alert(
  p_metric text, p_bad boolean, p_ok boolean,
  p_bad_msg text, p_ok_msg text
) returns void
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  s     public.settings%rowtype;
  st    public.alert_state%rowtype;
  topic text;
begin
  select * into s from public.settings where id = 1;
  select ntfy_topic into topic from public.notify_secret where id = 1;

  insert into public.alert_state (metric) values (p_metric) on conflict do nothing;
  select * into st from public.alert_state where metric = p_metric for update;

  if p_bad and not st.active then
    update public.alert_state set active = true where metric = p_metric;
    if st.last_sent is null or st.last_sent < now() - make_interval(mins => s.cooldown_min) then
      perform net.http_post(
        url  := 'https://ntfy.sh',
        body := jsonb_build_object(
          'topic', topic, 'title', 'sorami', 'message', p_bad_msg,
          'priority', 4, 'tags', jsonb_build_array('warning')));
      update public.alert_state set last_sent = now() where metric = p_metric;
    end if;
  elsif p_ok and st.active then
    update public.alert_state set active = false where metric = p_metric;
    if s.notify_recovery then
      perform net.http_post(
        url  := 'https://ntfy.sh',
        body := jsonb_build_object(
          'topic', topic, 'title', 'sorami', 'message', p_ok_msg,
          'priority', 2, 'tags', jsonb_build_array('white_check_mark')));
    end if;
  end if;
end $$;

-- ===== 値が届くたびに呼ばれる =====
create or replace function public.sorami_check_thresholds()
returns trigger
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  s public.settings%rowtype;
begin
  select * into s from public.settings where id = 1;
  if not found or not s.notify_enabled then
    return new;
  end if;

  -- 基準値ぎりぎりで通知が往復しないよう、戻りの判定には少し余裕（ヒステリシス）を持たせる
  if s.co2_max is not null then
    perform public.sorami_alert('co2',
      new.co2 > s.co2_max, new.co2 <= s.co2_max - 50,
      format('CO2が %s ppm になりました（基準 %s）。換気しましょう', new.co2, s.co2_max),
      format('CO2が %s ppm に下がりました', new.co2));
  end if;

  if s.hum_min is not null then
    perform public.sorami_alert('hum_low',
      new.humidity < s.hum_min, new.humidity >= s.hum_min + 2,
      format('湿度が %s%% に下がりました（基準 %s%%）。乾燥に注意', round(new.humidity::numeric, 1), s.hum_min),
      format('湿度が %s%% に戻りました', round(new.humidity::numeric, 1)));
  end if;

  if s.hum_max is not null then
    perform public.sorami_alert('hum_high',
      new.humidity > s.hum_max, new.humidity <= s.hum_max - 2,
      format('湿度が %s%% に上がりました（基準 %s%%）。カビに注意', round(new.humidity::numeric, 1), s.hum_max),
      format('湿度が %s%% に戻りました', round(new.humidity::numeric, 1)));
  end if;

  if s.temp_min is not null then
    perform public.sorami_alert('temp_low',
      new.temperature < s.temp_min, new.temperature >= s.temp_min + 0.5,
      format('室温が %s℃ に下がりました（基準 %s℃）', round(new.temperature::numeric, 1), s.temp_min),
      format('室温が %s℃ に戻りました', round(new.temperature::numeric, 1)));
  end if;

  if s.temp_max is not null then
    perform public.sorami_alert('temp_high',
      new.temperature > s.temp_max, new.temperature <= s.temp_max - 0.5,
      format('室温が %s℃ に上がりました（基準 %s℃）', round(new.temperature::numeric, 1), s.temp_max),
      format('室温が %s℃ に戻りました', round(new.temperature::numeric, 1)));
  end if;

  return new;
exception when others then
  -- 通知で失敗しても、測定値の保存は止めない
  raise warning 'sorami notify error: %', sqlerrm;
  return new;
end $$;

-- Webページ（anon）から関数を直接呼べないようにする
revoke all on function public.sorami_alert(text, boolean, boolean, text, text) from public, anon, authenticated;
revoke all on function public.sorami_check_thresholds() from public, anon, authenticated;

drop trigger if exists sorami_notify on public.readings;
create trigger sorami_notify
  after insert on public.readings
  for each row execute function public.sorami_check_thresholds();

-- ===== これをntfyアプリで購読 =====
select ntfy_topic as "ntfyアプリで購読するトピック名" from public.notify_secret;
