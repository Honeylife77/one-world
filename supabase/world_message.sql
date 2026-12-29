-- ONE WORLD: WORLD MESSAGE
-- Supabase SQL Editor에서 전체 실행하세요.

create table if not exists public.direct_messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(trim(body)) between 1 and 5000),
  created_at timestamptz not null default now(),
  read_at timestamptz,
  sender_deleted_at timestamptz,
  recipient_deleted_at timestamptz,
  constraint direct_messages_not_self check (sender_id <> recipient_id)
);

create index if not exists direct_messages_sender_created_idx
  on public.direct_messages (sender_id, created_at desc)
  where sender_deleted_at is null;
create index if not exists direct_messages_recipient_created_idx
  on public.direct_messages (recipient_id, created_at desc)
  where recipient_deleted_at is null;
create index if not exists direct_messages_unread_idx
  on public.direct_messages (recipient_id, created_at desc)
  where read_at is null and recipient_deleted_at is null;

create table if not exists public.user_message_blocks (
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint user_message_blocks_not_self check (blocker_id <> blocked_id)
);

alter table public.direct_messages enable row level security;
alter table public.user_message_blocks enable row level security;

create or replace function public.is_direct_message_blocked(p_sender_id uuid, p_recipient_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $
  select exists (
    select 1
      from public.user_message_blocks b
     where (b.blocker_id = p_sender_id and b.blocked_id = p_recipient_id)
        or (b.blocker_id = p_recipient_id and b.blocked_id = p_sender_id)
  );
$;

revoke all on function public.is_direct_message_blocked(uuid, uuid) from public;
grant execute on function public.is_direct_message_blocked(uuid, uuid) to authenticated;

drop policy if exists "Users read their own direct messages" on public.direct_messages;
create policy "Users read their own direct messages"
on public.direct_messages for select to authenticated
using (
  (sender_id = auth.uid() and sender_deleted_at is null)
  or
  (recipient_id = auth.uid() and recipient_deleted_at is null)
);

drop policy if exists "Users send direct messages" on public.direct_messages;
create policy "Users send direct messages"
on public.direct_messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and recipient_id <> auth.uid()
  and not public.is_direct_message_blocked(auth.uid(), recipient_id)
);

drop policy if exists "Users view their own message blocks" on public.user_message_blocks;
create policy "Users view their own message blocks"
on public.user_message_blocks for select to authenticated
using (blocker_id = auth.uid());

drop policy if exists "Users create their own message blocks" on public.user_message_blocks;
create policy "Users create their own message blocks"
on public.user_message_blocks for insert to authenticated
with check (blocker_id = auth.uid() and blocked_id <> auth.uid());

drop policy if exists "Users remove their own message blocks" on public.user_message_blocks;
create policy "Users remove their own message blocks"
on public.user_message_blocks for delete to authenticated
using (blocker_id = auth.uid());

-- 읽음 처리: 수신자만 자신의 메시지를 읽음 처리할 수 있습니다.
create or replace function public.mark_direct_message_read(p_message_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.direct_messages
     set read_at = pg_catalog.now()
   where id = p_message_id
     and recipient_id = auth.uid()
     and read_at is null
     and recipient_deleted_at is null;
  return found;
end;
$$;

-- 삭제는 사용자별 숨김 처리이며, 상대방의 쪽지함에는 영향을 주지 않습니다.
create or replace function public.delete_direct_message_for_me(p_message_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.direct_messages
     set sender_deleted_at = case
           when sender_id = auth.uid() then pg_catalog.now()
           else sender_deleted_at
         end,
         recipient_deleted_at = case
           when recipient_id = auth.uid() then pg_catalog.now()
           else recipient_deleted_at
         end
   where id = p_message_id
     and (sender_id = auth.uid() or recipient_id = auth.uid());
  return found;
end;
$$;

revoke all on function public.mark_direct_message_read(uuid) from public;
revoke all on function public.delete_direct_message_for_me(uuid) from public;
grant execute on function public.mark_direct_message_read(uuid) to authenticated;
grant execute on function public.delete_direct_message_for_me(uuid) to authenticated;

grant select, insert on public.direct_messages to authenticated;
grant select, insert, delete on public.user_message_blocks to authenticated;
revoke update, delete on public.direct_messages from authenticated;

-- Supabase Realtime에 쪽지 테이블 등록 (이미 등록된 경우 건너뜀)
do $$
begin
  if not exists (
    select 1
      from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'direct_messages'
  ) then
    alter publication supabase_realtime add table public.direct_messages;
  end if;
end;
$$;
