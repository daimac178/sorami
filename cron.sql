-- sorami 定期チェック（停止検知・朝のまとめ）
-- 先に notify.sql を実行してから、このファイルを SQL Editor で Run（何度実行してもOK）

create extension if not exists pg_cron;

-- ===== 設定項目を追加（Webページから変更できる） =====
alter table public.settings add column if not exists offline_min    int     default 10;
alter table public.settings add column if not exists report_enabled boolean not null default true;
alter table public.settings add column if not exists report_hour    int     not null default 7;
alter table public.settings add column if not exists report_hours   int     not null default 9;

alter table public.settings drop constraint if exists settings_offline_min_chk;
alter table public.settings add  constraint settings_offline_min_chk  check (offline_min between 5 and 1440);
alter table public.settings drop constraint if exists settings_report_hour_chk;
alter table public.settings add  constraint settings_report_hour_chk  check (report_hour between 0 and 23);
alter table public.settings drop constraint if exists settings_report_hours_chk;
alter table public.settings add  constraint settings_report_hours_chk check (report_hours between 1 and 24);

-- ===== 5分ごとに実行される処理 =====
create or replace function public.sorami_cron()
returns void
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  s        public.settings%rowtype;
  st       public.alert_state%rowtype;
  topic    text;
  last_at  timestamptz;
  jst      timestamp := now() at time zone 'Asia/Tokyo';
  r        record;
  over_min int;
  over_txt text;
  msg      text;
begin
  select * into s from public.settings where id = 1;
  if not found or not s.notify_enabled then
    return;
  end if;
  select ntfy_topic into topic from public.notify_secret where id = 1;

  -- ---------- 1. 停止検知 ----------
  if s.offline_min is not null then
    select max(created_at) into last_at from public.readings;
    if last_at is not null then
      perform public.sorami_alert(
        'offline',
        last_at < now() - make_interval(mins => s.offline_min),
        last_at >= now() - interval '3 minutes',
        format('soramiのデータが%s分以上届いていません（最終 %s）。電源やWi-Fiを確認してください',
               s.offline_min, to_char(last_at at time zone 'Asia/Tokyo', 'HH24:MI')),
        'soramiのデータ受信が再開しました');
    end if;
  end if;

  -- ---------- 2. 朝のまとめ（指定した時刻に1日1回） ----------
  if s.report_enabled and extract(hour from jst) = s.report_hour then
    insert into public.alert_state (metric) values ('report') on conflict do nothing;
    select * into st from public.alert_state where metric = 'report' for update;

    if st.last_sent is null or (st.last_sent at time zone 'Asia/Tokyo')::date < jst::date then
      select count(*)                                                   as n,
             round(avg(co2))                                            as co2_avg,
             max(co2)                                                   as co2_peak,
             count(*) filter (where co2 > coalesce(s.co2_max, 1000))    as n_over,
             round(min(temperature)::numeric, 1)                        as t_min,
             round(max(temperature)::numeric, 1)                        as t_max,
             round(min(humidity)::numeric)                              as h_min,
             round(max(humidity)::numeric)                              as h_max
        into r
        from public.readings
       where created_at >= now() - make_interval(hours => s.report_hours);

      if r.n = 0 then
        msg := format('過去%s時間のデータがありません', s.report_hours);
      else
        over_min := round(r.n_over::numeric / r.n * s.report_hours * 60);
        over_txt := case
          when over_min = 0  then 'なし'
          when over_min < 60 then format('約%s分', over_min)
          else format('約%s時間%s分', over_min / 60, over_min % 60)
        end;
        msg := format(
          E'%s〜%s のまとめ\nCO2 平均 %s / 最大 %s ppm\n%s ppm超え：%s\n室温 %s〜%s℃　湿度 %s〜%s%%',
          to_char(jst - make_interval(hours => s.report_hours), 'HH24:MI'),
          to_char(jst, 'HH24:MI'),
          r.co2_avg, r.co2_peak,
          coalesce(s.co2_max, 1000), over_txt,
          r.t_min, r.t_max, r.h_min, r.h_max);
      end if;

      perform net.http_post(
        url  := 'https://ntfy.sh',
        body := jsonb_build_object(
          'topic', topic, 'title', 'sorami 朝のまとめ', 'message', msg,
          'priority', 3, 'tags', jsonb_build_array('sunrise')));
      update public.alert_state set last_sent = now() where metric = 'report';
    end if;
  end if;
exception when others then
  raise warning 'sorami cron error: %', sqlerrm;
end $$;

revoke all on function public.sorami_cron() from public, anon, authenticated;

-- ===== 5分ごとに実行（同じ名前なら上書き） =====
select cron.schedule('sorami-cron', '*/5 * * * *', 'select public.sorami_cron()');

select jobname, schedule, command from cron.job where jobname = 'sorami-cron';
