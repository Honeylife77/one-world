-- ASK THE WORLD: 답변 채택 취소 전용 함수
-- 질문 작성자 또는 관리자만 채택된 답변을 취소할 수 있습니다.

create or replace function public.unaccept_answer(p_question_id uuid)
returns void
language sql
security definer
set search_path = ''
as 'update public.answers a
       set is_accepted = false
     where a.question_id = p_question_id
       and a.is_accepted is true
       and exists (
         select 1
           from public.questions q
          where q.id = p_question_id
            and (
              q.author_id = auth.uid()
              or exists (
                select 1
                  from public.profiles p
                 where p.id = auth.uid()
                   and p.is_admin is true
              )
            )
       )';

revoke all on function public.unaccept_answer(uuid) from public;
grant execute on function public.unaccept_answer(uuid) to authenticated;
