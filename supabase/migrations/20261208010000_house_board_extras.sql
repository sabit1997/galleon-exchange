-- 기숙사 대항전 보드 추가 데이터 — 명예의전당(공개) · 반장·학생회장·시즌 MVP(멤버 전용).
--
--   house_hall_of_fame   지난 시즌 기록. 우승 기숙사 · 기숙사별 최종 점수 · 참여 인원.
--                        이름이 없으니 누구나 읽는다. 봇이 최근 10시즌을 upsert 한다.
--   house_board_private  이름이 들어가는 묶음 (길드당 한 줄, jsonb 통째 교체).
--                        officers  = { president: {...} | null, prefects: { <house>: {...} | null } }
--                        season_mvps = [{ season_id, top: [{ name, house, points }] }]
--                        서버 멤버(is_guild_member)만 읽는다.

create table public.house_hall_of_fame (
  guild_id       text not null,
  season_id      integer not null,
  start_date     timestamptz not null,
  end_date       timestamptz not null,
  champion_house text,                 -- 1·2위 동점이면 null (우승 없음)
  totals         jsonb not null,       -- { "gryffindor": 1234, ... }
  total_points   bigint not null default 0,
  total_users    integer not null default 0,
  updated_at     timestamptz not null default now(),
  primary key (guild_id, season_id)
);

create table public.house_board_private (
  guild_id    text primary key,
  officers    jsonb not null default '{}'::jsonb,
  season_mvps jsonb not null default '[]'::jsonb,
  updated_at  timestamptz not null default now()
);

alter table public.house_hall_of_fame  enable row level security;
alter table public.house_board_private enable row level security;

create policy "public hall of fame"  on public.house_hall_of_fame  for select to anon, authenticated using (true);
create policy "member board private" on public.house_board_private for select to authenticated using (public.is_guild_member(guild_id));

alter publication supabase_realtime add table public.house_hall_of_fame, public.house_board_private;
