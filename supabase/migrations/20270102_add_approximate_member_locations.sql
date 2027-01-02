-- ONE WORLD: private storage and privacy-filtered public access for approximate member locations.
-- Coordinates are stored only after the browser rounds them to two decimal places.
-- The public RPC never returns a member ID, nickname, email, or exact coordinates.

create table if not exists public.member_approximate_locations (
  user_id uuid primary key references auth.users(id) on delete cascade,
  latitude numeric(5,2) not null,
  longitude numeric(6,2) not null,
  updated_at timestamptz not null default now(),
  constraint member_approximate_locations_latitude_range
    check (latitude between -90 and 90),
  constraint member_approximate_locations_longitude_range
    check (longitude between -180 and 180)
);

alter table public.member_approximate_locations enable row level security;

drop policy if exists member_approximate_locations_select_own
  on public.member_approximate_locations;
create policy member_approximate_locations_select_own
  on public.member_approximate_locations
  for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists member_approximate_locations_insert_consented_own
  on public.member_approximate_locations;
create policy member_approximate_locations_insert_consented_own
  on public.member_approximate_locations
  for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.profiles p
      where p.id = (select auth.uid())
        and p.location_consent is true
    )
  );

drop policy if exists member_approximate_locations_update_consented_own
  on public.member_approximate_locations;
create policy member_approximate_locations_update_consented_own
  on public.member_approximate_locations
  for update to authenticated
  using (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.profiles p
      where p.id = (select auth.uid())
        and p.location_consent is true
    )
  )
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1 from public.profiles p
      where p.id = (select auth.uid())
        and p.location_consent is true
    )
  );

drop policy if exists member_approximate_locations_delete_own
  on public.member_approximate_locations;
create policy member_approximate_locations_delete_own
  on public.member_approximate_locations
  for delete to authenticated
  using (user_id = (select auth.uid()));

grant select, insert, delete
  on table public.member_approximate_locations to authenticated;
grant update (latitude, longitude, updated_at)
  on table public.member_approximate_locations to authenticated;

-- A user withdrawing consent immediately removes their saved approximate location.
create or replace function public.clear_location_when_consent_withdrawn()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.location_consent is true and new.location_consent is false then
    delete from public.member_approximate_locations
    where user_id = new.id;
  end if;
  return new;
end;
$$;

drop trigger if exists profiles_clear_location_on_consent_withdrawal
  on public.profiles;
create trigger profiles_clear_location_on_consent_withdrawal
after update of location_consent on public.profiles
for each row
execute function public.clear_location_when_consent_withdrawn();

revoke all on function public.clear_location_when_consent_withdrawn()
  from public, anon, authenticated;

-- Public map access exposes only approximate coordinates and country code.
-- No user identifier or profile details are returned.
create or replace function public.get_public_approximate_member_locations()
returns table (
  country_code text,
  latitude numeric,
  longitude numeric
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.country_code::text,
         l.latitude,
         l.longitude
  from public.member_approximate_locations l
  join public.profiles p on p.id = l.user_id
  where p.location_consent is true
    and l.latitude is not null
    and l.longitude is not null;
$$;

revoke all on function public.get_public_approximate_member_locations()
  from public;
grant execute on function public.get_public_approximate_member_locations()
  to anon, authenticated;

comment on table public.member_approximate_locations is
  'Private per-member approximate map coordinates. Direct reads are limited to the owner; public map access uses a privacy-filtered RPC.';
