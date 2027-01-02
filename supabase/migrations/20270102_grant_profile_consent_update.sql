-- ONE WORLD: allow signed-in users to update only their editable profile fields.
-- Column-level grants avoid granting UPDATE access to admin-controlled columns.
grant update (nickname, country_code, location_consent, location_consent_updated_at)
on table public.profiles
to authenticated;
