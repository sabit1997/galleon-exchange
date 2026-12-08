-- profiles.discord_id 를 디스코드가 확인해 준 값에서만 만든다.
--
-- 문제: handle_new_user() 가 auth.users.raw_user_meta_data->>'provider_id' 를 믿었다.
--   이 값은 가입하는 사람이 정할 수 있다 — 이메일 가입에서
--   signUp({ options: { data: { provider_id: '<남의 디스코드 ID>' } } }) 로 넣으면
--   남의 discord_id 로 프로필이 생기고, my_discord_id() / is_guild_member() 를 거쳐
--   그 사람의 계좌로 trade 하거나 멤버 전용 데이터(이름·피드)를 읽을 수 있었다.
--
-- 고침:
--   1) 프로필은 auth.identities 에 provider = 'discord' 행이 생길 때만 만든다.
--      identities.provider_id 는 GoTrue 가 OAuth 응답에서 채우므로 사용자가 못 바꾼다.
--   2) my_discord_id() 도 프로필의 discord_id 가 그 사용자의 디스코드 identity 와
--      일치할 때만 돌려준다 (프로필이 어떤 경로로 잘못 생겨도 권한으로 이어지지 않게).
--
-- 적용 시점 확인: 프로필 9개 전부 디스코드 identity 와 일치, 이메일 identity 0개.

drop trigger if exists on_auth_user_created on auth.users;

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.provider <> 'discord' or new.provider_id is null then
    return new;
  end if;
  insert into public.profiles (user_id, discord_id, display_name, avatar_url)
  values (
    new.user_id,
    new.provider_id,
    coalesce(new.identity_data->>'full_name', new.identity_data->>'name'),
    new.identity_data->>'avatar_url'
  )
  on conflict (user_id) do nothing;
  return new;
end $$;

create trigger on_auth_discord_identity_created
  after insert on auth.identities
  for each row execute function public.handle_new_user();

create or replace function public.my_discord_id() returns text
language sql stable security definer set search_path = public as $$
  select p.discord_id
    from public.profiles p
    join auth.identities i
      on i.user_id = p.user_id and i.provider = 'discord' and i.provider_id = p.discord_id
   where p.user_id = auth.uid()
$$;

-- create or replace 는 권한을 유지하지만, 20261028010000 과 같은 상태를 명시해 둔다.
revoke all on function public.handle_new_user() from public, anon, authenticated;
revoke all on function public.my_discord_id() from public, anon;
grant execute on function public.my_discord_id() to authenticated;
