-- ============================================================================
-- PharmaTrack Pro — 008 Profile repair
--
-- Profiles are created by a trigger on auth.users. Accounts that signed up
-- before the migrations were applied (or while the trigger was missing) have
-- no profile, and the app cannot load them. This migration:
--   1. back-fills a profile for every existing auth user that lacks one;
--   2. adds ensure_profile(), which the app calls to self-heal on sign-in.
-- Safe to run more than once.
-- ============================================================================

insert into public.profiles (id, email, full_name, phone)
select u.id, u.email, coalesce(u.raw_user_meta_data->>'full_name', ''), u.raw_user_meta_data->>'phone'
  from auth.users u
 where u.email is not null
   and not exists (select 1 from public.profiles p where p.id = u.id)
on conflict do nothing;

create or replace function public.ensure_profile()
returns public.profiles language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_profile public.profiles;
begin
  if v_uid is null then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;

  insert into public.profiles (id, email, full_name, phone)
  select u.id, u.email, coalesce(u.raw_user_meta_data->>'full_name', ''), u.raw_user_meta_data->>'phone'
    from auth.users u
   where u.id = v_uid and u.email is not null
  on conflict do nothing;

  select * into v_profile from public.profiles where id = v_uid;
  if not found then
    raise exception 'Your account profile could not be created. Contact support.' using errcode = 'P0002';
  end if;
  return v_profile;
end;
$$;

revoke execute on function public.ensure_profile() from public, anon;
grant execute on function public.ensure_profile() to authenticated;
