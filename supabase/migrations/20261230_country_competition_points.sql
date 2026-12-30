-- Country competition points for ONE WORLD.
-- Run once in Supabase SQL Editor after the existing challenge setup.
-- Daily caps are enforced on the database, not in the browser.

create table if not exists public.country_competition_points (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  country_code text not null,
  activity_type text not null check (activity_type in ('post','comment','vote','answer')),
  source_id text not null,
  dedupe_key text not null,
  points integer not null check (points > 0),
  created_at timestamptz not null default now(),
  unique (user_id, activity_type, dedupe_key)
);

create index if not exists country_competition_points_created_idx
  on public.country_competition_points (created_at desc);
create index if not exists country_competition_points_country_created_idx
  on public.country_competition_points (country_code, created_at desc);
create index if not exists country_competition_points_user_created_idx
  on public.country_competition_points (user_id, created_at desc);

alter table public.country_competition_points enable row level security;
drop policy if exists "Anyone can read country competition points" on public.country_competition_points;
create policy "Anyone can read country competition points"
  on public.country_competition_points for select using (true);
revoke insert, update, delete on public.country_competition_points from anon, authenticated;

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
  v_day_start timestamptz := date_trunc('day', now() at time zone 'UTC') at time zone 'UTC';
  v_count integer;
  v_total integer;
begin
  if p_user_id is null or p_source_id is null or p_dedupe_key is null then return; end if;

  -- Serialize the member's daily awards to prevent concurrent requests bypassing caps.
  perform pg_advisory_xact_lock(hashtextextended(p_user_id::text || ':' || v_day_start::text, 0));

  select upper(country_code) into v_country
  from public.profiles where id = p_user_id;

  if v_country is null or length(v_country) <> 2 then return; end if;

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

revoke all on function public.award_country_competition_points(uuid, text, text, text, integer, integer) from public, anon, authenticated;

create or replace function public.handle_country_competition_activity()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_post_author uuid;
  v_question_author uuid;
begin
  if tg_op = 'DELETE' then
    delete from public.country_competition_points
    where activity_type =
      case tg_table_name
        when 'posts' then 'post'
        when 'comments' then 'comment'
        when 'vote_records' then 'vote'
        when 'answers' then 'answer'
      end
      and source_id = case when tg_table_name = 'vote_records' then old.vote_id::text || ':' || old.user_id::text else old.id::text end;
    return old;
  end if;

  if tg_table_name = 'posts' then
    if new.service_type in ('talk','my_country','same_time','good_thing')
       and coalesce(new.category,'') <> '오류 보고' then
      perform public.award_country_competition_points(new.author_id, 'post', new.id::text, new.id::text, 2, 1);
    end if;
  elsif tg_table_name = 'comments' then
    select author_id into v_post_author
    from public.posts where id = new.post_id;
    if v_post_author is not null and v_post_author <> new.author_id then
      perform public.award_country_competition_points(new.author_id, 'comment', new.id::text, new.post_id::text, 1, 3);
    end if;
  elsif tg_table_name = 'vote_records' then
    perform public.award_country_competition_points(new.user_id, 'vote', new.vote_id::text || ':' || new.user_id::text, new.vote_id::text || ':' || new.user_id::text, 1, 3);
  elsif tg_table_name = 'answers' then
    select author_id into v_question_author
    from public.questions where id = new.question_id;
    if v_question_author is not null and v_question_author <> new.author_id then
      perform public.award_country_competition_points(new.author_id, 'answer', new.id::text, new.id::text, 2, 2);
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public.handle_country_competition_activity() from public, anon, authenticated;

drop trigger if exists award_country_points_from_posts on public.posts;
create trigger award_country_points_from_posts
  after insert or delete on public.posts
  for each row execute function public.handle_country_competition_activity();

drop trigger if exists award_country_points_from_comments on public.comments;
create trigger award_country_points_from_comments
  after insert or delete on public.comments
  for each row execute function public.handle_country_competition_activity();

drop trigger if exists award_country_points_from_vote_records on public.vote_records;
create trigger award_country_points_from_vote_records
  after insert or delete on public.vote_records
  for each row execute function public.handle_country_competition_activity();

drop trigger if exists award_country_points_from_answers on public.answers;
create trigger award_country_points_from_answers
  after insert or delete on public.answers
  for each row execute function public.handle_country_competition_activity();

grant select on public.country_competition_points to anon, authenticated;
