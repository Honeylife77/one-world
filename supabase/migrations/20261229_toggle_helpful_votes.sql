-- ONE WORLD: 답변별 회원 1인 1추천 토글
-- Supabase SQL Editor에서 한 번 실행하세요.
create or replace function public.toggle_helpful(p_type text, p_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_vote_id uuid;
begin
  if v_user_id is null then raise exception 'Authentication required'; end if;
  if p_type <> 'answer' then raise exception 'Unsupported helpful target type'; end if;

  perform 1 from public.answers where id = p_id for update;
  if not found then raise exception 'Answer not found'; end if;

  select id into v_vote_id
  from public.helpful_votes
  where user_id = v_user_id and target_type = p_type and target_id = p_id
  limit 1;

  if v_vote_id is not null then
    delete from public.helpful_votes where id = v_vote_id;
    update public.answers
      set helpful_count = greatest(coalesce(helpful_count, 0) - 1, 0)
      where id = p_id;
    return false;
  else
    insert into public.helpful_votes (user_id, target_type, target_id)
    values (v_user_id, p_type, p_id);
    update public.answers
      set helpful_count = coalesce(helpful_count, 0) + 1
      where id = p_id;
    return true;
  end if;
end;
$$;

revoke all on function public.toggle_helpful(text, uuid) from public;
grant execute on function public.toggle_helpful(text, uuid) to authenticated;
