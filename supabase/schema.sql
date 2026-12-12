-- Supabase の SQL Editor で実行
create table if not exists public.readings (
  id          bigint generated always as identity primary key,
  created_at  timestamptz not null default now(),
  device_id   text        not null default 'pico-1',
  co2         integer     not null,
  temperature real        not null,
  humidity    real        not null
);

create index if not exists readings_created_at_idx
  on public.readings (created_at desc);

alter table public.readings enable row level security;

grant select, insert on public.readings to anon;

-- Picoからの書き込み：ありえない値は弾く
drop policy if exists "device insert" on public.readings;
create policy "device insert" on public.readings
  for insert to anon
  with check (
    co2 between 0 and 40000
    and temperature between -20 and 60
    and humidity between 0 and 100
  );

-- Webページからの読み取り
drop policy if exists "public read" on public.readings;
create policy "public read" on public.readings
  for select to anon
  using (true);
