-- 기숙사 대항전 보드 (hogwarts-board 사이트용).
--
-- 증권과 같은 프로젝트를 쓰지만 서로 참조하지 않는다. 봇이 service key 로 쓰고,
-- 사이트는 읽기만 한다.
--
--   house_totals    기숙사별 현재 총점. 봇의 houseTotals 를 그대로 옮긴 값이다 —
--                   이벤트 합으로 계산하지 않는다 (퇴출·시즌 초기화처럼 이벤트 없이
--                   총점이 바뀌는 경로가 있다). 누구나 읽는다.
--   house_season    현재 시즌 번호와 기간. 누구나 읽는다.
--   house_snapshots 총점 이력 (추이 그래프). 봇이 바뀌었을 때만, 최소 간격을 두고
--                   한 줄씩 남긴다. 누구나 읽는다.
--   house_events    누가 몇 점을 왜 얻었나. 이름이 들어 있으니 서버 멤버만 읽는다.

create table public.house_totals (
  guild_id   text not null,
  house      text not null,
  label      text not null,
  emoji      text,
  total      bigint not null default 0,
  updated_at timestamptz not null default now(),
  primary key (guild_id, house)
);

create table public.house_season (
  guild_id   text primary key,
  season_id  integer not null,
  start_date timestamptz not null,
  end_date   timestamptz not null,
  updated_at timestamptz not null default now()
);

create table public.house_snapshots (
  id        bigserial primary key,
  guild_id  text not null,
  season_id integer not null,
  totals    jsonb not null,           -- { "gryffindor": 1234, ... }
  taken_at  timestamptz not null default now()
);
create index house_snapshots_guild_season on public.house_snapshots (guild_id, season_id, taken_at);

create table public.house_events (
  id           bigserial primary key,
  guild_id     text not null,
  discord_id   text not null,
  display_name text not null,
  house        text not null,
  delta        integer not null,
  kind         text not null,         -- focus · media · snitch · egg · mission · admin · penalty · trial · other
  label        text not null,         -- 화면에 그대로 쓰는 문구 (봇이 만든다)
  event_key    text not null unique,
  occurred_at  timestamptz not null
);
create index house_events_guild_time on public.house_events (guild_id, occurred_at desc);

alter table public.house_totals    enable row level security;
alter table public.house_season    enable row level security;
alter table public.house_snapshots enable row level security;
alter table public.house_events    enable row level security;

create policy "public house totals"    on public.house_totals    for select to anon, authenticated using (true);
create policy "public house season"    on public.house_season    for select to anon, authenticated using (true);
create policy "public house snapshots" on public.house_snapshots for select to anon, authenticated using (true);
create policy "member house events"    on public.house_events    for select to authenticated using (public.is_guild_member(guild_id));

-- 이번 주(KST 월요일 04:00 부터) 개인별 기숙사 점수 합. 봇의 주 경계
-- (kstMissionWeekKey) 와 같다. 이름이 나가므로 멤버가 아니면 빈 결과.
create function public.house_weekly_top(p_guild text, p_limit integer default 10)
returns table (discord_id text, display_name text, house text, points bigint)
language sql stable security definer set search_path = public as $$
  with bounds as (
    select (date_trunc('week', (now() at time zone 'Asia/Seoul') - interval '4 hours') + interval '4 hours')
             at time zone 'Asia/Seoul' as week_start
  ), sums as (
    select e.discord_id, sum(e.delta)::bigint as points
      from public.house_events e, bounds b
     where e.guild_id = p_guild and e.occurred_at >= b.week_start
     group by e.discord_id
  )
  select s.discord_id,
         (select e.display_name from public.house_events e
           where e.guild_id = p_guild and e.discord_id = s.discord_id
           order by e.occurred_at desc limit 1),
         (select e.house from public.house_events e
           where e.guild_id = p_guild and e.discord_id = s.discord_id
           order by e.occurred_at desc limit 1),
         s.points
    from sums s
   where public.is_guild_member(p_guild) and s.points > 0
   order by s.points desc
   limit greatest(1, least(coalesce(p_limit, 10), 50))
$$;

revoke all on function public.house_weekly_top(text, integer) from public, anon;
grant execute on function public.house_weekly_top(text, integer) to authenticated;

alter publication supabase_realtime add table
  public.house_totals, public.house_season, public.house_snapshots, public.house_events;
