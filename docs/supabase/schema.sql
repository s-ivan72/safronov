-- Черновик схемы Supabase для «Мой Навигатор» (этап 6). НЕ ПРИМЕНЕНО: проекта и аккаунта нет.
-- Применять в SQL Editor нового проекта Supabase после решения Ивана (см. README.md рядом).
-- Принципы: офлайн-первым пишет телефон, сервер только принимает и раздаёт; удаление — только своих записей;
-- вход — анонимный (Supabase Anonymous Sign-Ins), у каждого устройства свой auth.uid().

create extension if not exists "pgcrypto";

-- ---------- Профиль устройства (необязательно; ник для подписи отзывов) ----------
create table if not exists public.devices (
  id          uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  nickname    text check (char_length(nickname) <= 40),
  created_at  timestamptz not null default now(),
  banned      boolean not null default false
);

-- ---------- Отчёты о состоянии избушек ----------
create table if not exists public.hut_reports (
  id           uuid primary key default gen_random_uuid(),
  hut_key      text not null check (hut_key ~ '^(osm|user):'),   -- как в приложении: osm:lat,lon / user:<uuid>
  hut_lat      double precision not null check (hut_lat between 48 and 62),
  hut_lon      double precision not null check (hut_lon between 78 and 102),
  condition    text not null check (condition in ('ok', 'damaged', 'looted')),
  observed_on  date not null check (observed_on <= current_date + 1),
  note         text check (char_length(note) <= 1000),
  author       uuid not null default auth.uid() references auth.users (id) on delete cascade,
  client_id    text not null,                                    -- id записи в телефоне: защита от повторной отправки
  created_at   timestamptz not null default now(),
  hidden       boolean not null default false,                   -- скрыто модератором
  unique (author, client_id)
);
create index if not exists hut_reports_key on public.hut_reports (hut_key, observed_on desc);
create index if not exists hut_reports_created on public.hut_reports (created_at);

-- ---------- Отзывы ----------
create table if not exists public.hut_reviews (
  id          uuid primary key default gen_random_uuid(),
  hut_key     text not null check (hut_key ~ '^(osm|user):'),
  text        text not null check (char_length(text) between 1 and 2000),
  author      uuid not null default auth.uid() references auth.users (id) on delete cascade,
  client_id   text not null,
  created_at  timestamptz not null default now(),
  hidden      boolean not null default false,
  unique (author, client_id)
);
create index if not exists hut_reviews_key on public.hut_reviews (hut_key, created_at desc);

-- ---------- Фото (сам файл — в Storage, бакет hut-photos) ----------
create table if not exists public.hut_photos (
  id            uuid primary key default gen_random_uuid(),
  hut_key       text not null check (hut_key ~ '^(osm|user):'),
  storage_path  text not null unique,                            -- <author>/<uuid>.jpg
  bytes         integer not null check (bytes between 1 and 3000000),
  taken_at      timestamptz not null,
  author        uuid not null default auth.uid() references auth.users (id) on delete cascade,
  client_id     text not null,
  created_at    timestamptz not null default now(),
  hidden        boolean not null default false,
  unique (author, client_id)
);
create index if not exists hut_photos_key on public.hut_photos (hut_key, taken_at desc);

-- ---------- Отметки о переправах ----------
create table if not exists public.crossing_marks (
  id            uuid primary key default gen_random_uuid(),
  crossing_key  text not null check (crossing_key ~ '^(ice|osm):'),  -- ice:<id из набора> / osm:<регион>:lat,lon
  open          boolean not null,
  since         date not null check (since <= current_date + 30),
  note          text check (char_length(note) <= 500),
  author        uuid not null default auth.uid() references auth.users (id) on delete cascade,
  client_id     text not null,
  created_at    timestamptz not null default now(),
  hidden        boolean not null default false,
  unique (author, client_id)
);
create index if not exists crossing_marks_key on public.crossing_marks (crossing_key, since desc);

-- ---------- RLS: читать могут все вошедшие (в т.ч. анонимно), писать — только от своего имени ----------
alter table public.devices        enable row level security;
alter table public.hut_reports    enable row level security;
alter table public.hut_reviews    enable row level security;
alter table public.hut_photos     enable row level security;
alter table public.crossing_marks enable row level security;

create policy devices_self on public.devices
  for all to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- Шаблон для четырёх таблиц с полем author.
do $$
declare t text;
begin
  foreach t in array array['hut_reports', 'hut_reviews', 'hut_photos', 'crossing_marks'] loop
    execute format('create policy %1$s_read on public.%1$s for select to authenticated using (not hidden or author = auth.uid())', t);
    execute format($p$create policy %1$s_insert on public.%1$s for insert to authenticated
      with check (author = auth.uid() and not exists (select 1 from public.devices d where d.id = auth.uid() and d.banned))$p$, t);
    execute format('create policy %1$s_delete_own on public.%1$s for delete to authenticated using (author = auth.uid())', t);
    -- update не разрешаем: исправление = новая запись (история сохраняется).
  end loop;
end $$;

-- ---------- Storage: бакет для фото ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('hut-photos', 'hut-photos', false, 3000000, array['image/jpeg'])
on conflict (id) do nothing;

-- Читать — всем вошедшим; класть и удалять — только в свою папку <auth.uid()>/...
create policy hut_photos_read on storage.objects
  for select to authenticated using (bucket_id = 'hut-photos');
create policy hut_photos_upload on storage.objects
  for insert to authenticated
  with check (bucket_id = 'hut-photos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy hut_photos_delete_own on storage.objects
  for delete to authenticated
  using (bucket_id = 'hut-photos' and (storage.foldername(name))[1] = auth.uid()::text);

-- ---------- Ограничение частоты (простая защита от спама): не больше 60 записей в час с устройства ----------
create or replace function public.rate_limit() returns trigger language plpgsql security definer set search_path = public as $$
declare n int;
begin
  execute format('select count(*) from public.%I where author = $1 and created_at > now() - interval ''1 hour''', tg_table_name)
    into n using new.author;
  if n >= 60 then raise exception 'слишком много записей, попробуйте позже'; end if;
  return new;
end $$;
create trigger hut_reports_rl    before insert on public.hut_reports    for each row execute function public.rate_limit();
create trigger hut_reviews_rl    before insert on public.hut_reviews    for each row execute function public.rate_limit();
create trigger hut_photos_rl     before insert on public.hut_photos     for each row execute function public.rate_limit();
create trigger crossing_marks_rl before insert on public.crossing_marks for each row execute function public.rate_limit();

-- ---------- Представление для приложения: последнее состояние избушки ----------
create or replace view public.hut_latest with (security_invoker = true) as
select distinct on (hut_key) hut_key, condition, observed_on, created_at
from public.hut_reports where not hidden
order by hut_key, observed_on desc, created_at desc;
