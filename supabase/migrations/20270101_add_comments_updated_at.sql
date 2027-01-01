-- Track the latest edit time for comments and replies.
alter table public.comments
  add column if not exists updated_at timestamptz;

update public.comments
set updated_at = created_at
where updated_at is null;

alter table public.comments
  alter column updated_at set default now();

create or replace function public.set_comments_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists set_comments_updated_at on public.comments;
create trigger set_comments_updated_at
before update on public.comments
for each row
execute function public.set_comments_updated_at();
