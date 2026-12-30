-- Fix deletion trigger: OLD.vote_id exists only on vote_records.
-- The previous CASE expression referenced OLD.vote_id for every table,
-- causing SQLSTATE 42703 when deleting posts, comments, or answers.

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
    if tg_table_name = 'vote_records' then
      delete from public.country_competition_points
      where activity_type = 'vote'
        and source_id = old.vote_id::text || ':' || old.user_id::text;
    elsif tg_table_name = 'posts' then
      delete from public.country_competition_points
      where activity_type = 'post'
        and source_id = old.id::text;
    elsif tg_table_name = 'comments' then
      delete from public.country_competition_points
      where activity_type = 'comment'
        and source_id = old.id::text;
    elsif tg_table_name = 'answers' then
      delete from public.country_competition_points
      where activity_type = 'answer'
        and source_id = old.id::text;
    end if;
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
