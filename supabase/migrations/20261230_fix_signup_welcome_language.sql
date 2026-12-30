-- ONE WORLD: ensure the signup-selected UI language is copied to profiles
-- BEFORE the automatic welcome-message AFTER INSERT trigger runs.
create or replace function public.set_profile_language_from_auth_metadata()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_signup_lang text;
begin
  select lower(nullif(u.raw_user_meta_data ->> 'preferred_lang', ''))
    into v_signup_lang
    from auth.users u
   where u.id = new.id;

  if v_signup_lang in (
    'ko','en','ja','zh','es','vi','fr','de','pt','hi',
    'ar','ru','id','bn','tr','th','it','nl','pl','tl'
  ) then
    new.preferred_lang := v_signup_lang;
  end if;

  return new;
end;
$$;

drop trigger if exists profiles_set_language_from_auth_metadata on public.profiles;
create trigger profiles_set_language_from_auth_metadata
before insert on public.profiles
for each row
execute function public.set_profile_language_from_auth_metadata();

revoke all on function public.set_profile_language_from_auth_metadata()
from public, anon, authenticated;
