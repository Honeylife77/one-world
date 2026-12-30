-- Exclude administrator activity from public country competition totals.
-- Apply after 20261230_country_competition_points.sql.

create or replace function public.award_country_competition_points(
  p_user_id uuid,
  p_activity_type text,
  p_source_id text,
  p_dedupe_key text,
  p_points integer,
  p_daily_limit integer
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_country text;
  v_is_admin boolean := false;
  v_day_start timestamptz := date_trunc('day', now() at time zone 'UTC') at time zone 'UTC';
  v_count integer;
  v_total integer;
begin
  if p_user_id is null or p_source_id is null or p_dedupe_key is null then return; end if;

  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text || ':' || v_day_start::text, 0));

  select upper(country_code), coalesce(is_admin, false)
    into v_country, v_is_admin
  from public.profiles
  where id = p_user_id;

  -- Administrators never earn country competition points.
  if v_is_admin or v_country is null or length(v_country) <> 2 then return; end if;

  select count(*) into v_count
  from public.country_competition_points
  where user_id = p_user_id
    and activity_type = p_activity_type
    and created_at >= v_day_start;

  if v_count >= p_daily_limit then return; end if;

  select coalesce(sum(points), 0) into v_total
  from public.country_competition_points
  where user_id = p_user_id and created_at >= v_day_start;

  if v_total + p_points > 8 then return; end if;

  insert into public.country_competition_points
    (user_id, country_code, activity_type, source_id, dedupe_key, points)
  values
    (p_user_id, v_country, p_activity_type, p_source_id, p_dedupe_key, p_points)
  on conflict (user_id, activity_type, dedupe_key) do nothing;
end;
$$;

-- Public ranking sources exclude all profiles marked as administrators.
create or replace view public.country_competition_points_public as
select cp.*
from public.country_competition_points cp
join public.profiles p on p.id = cp.user_id
where coalesce(p.is_admin, false) = false;

create or replace view public.challenge_logs_public_points as
select cl.*
from public.challenge_logs cl
join public.profiles p on p.id = cl.user_id
where coalesce(p.is_admin, false) = false;

grant select on public.country_competition_points_public to anon, authenticated;
grant select on public.challenge_logs_public_points to anon, authenticated;
