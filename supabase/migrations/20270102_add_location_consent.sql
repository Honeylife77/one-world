-- ONE WORLD: optional location-consent preference for signup and profile editing.
alter table public.profiles
  add column if not exists location_consent boolean not null default false,
  add column if not exists location_consent_updated_at timestamptz;

create or replace function public.set_profile_location_consent_from_auth_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_consent text;
begin
  select lower(coalesce(u.raw_user_meta_data ->> 'location_consent', 'false'))
    into v_consent
    from auth.users u
   where u.id = new.id;

  new.location_consent := (v_consent = 'true');
  if new.location_consent then
    new.location_consent_updated_at := coalesce(new.location_consent_updated_at, now());
  else
    new.location_consent_updated_at := null;
  end if;

  return new;
end;
$$;

drop trigger if exists profiles_set_location_consent_from_auth_metadata on public.profiles;
create trigger profiles_set_location_consent_from_auth_metadata
before insert on public.profiles
for each row
execute function public.set_profile_location_consent_from_auth_metadata();

revoke all on function public.set_profile_location_consent_from_auth_metadata()
from public, anon, authenticated;

comment on column public.profiles.location_consent is
  'Optional user consent to use approximate activity location for map dots. Defaults to false.';
comment on column public.profiles.location_consent_updated_at is
  'Timestamp when the user last saved their location-consent preference.';
