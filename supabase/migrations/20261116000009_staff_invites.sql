-- ============================================================================
-- PharmaTrack Pro — 009 Staff invites without the service-role key
--
-- Owners add staff by email:
--   • if that email already has an account, it joins the pharmacy at once;
--   • otherwise a pending invite is stored, and the person joins automatically
--     (with the chosen role and branch) the moment they sign up with that email.
-- Everything runs inside the database under the owner's own session, so no
-- secret key or backend server is required. Safe to run more than once.
-- ============================================================================

create table if not exists public.pharmacy_invites (
  id          uuid primary key default gen_random_uuid(),
  pharmacy_id uuid not null references public.pharmacies (id) on delete cascade,
  email       text not null check (email ~* '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
  full_name   text,
  role        public.member_role not null check (role <> 'owner'),
  branch_id   uuid references public.branches (id) on delete set null,
  invited_by  uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now(),
  accepted_at timestamptz
);
create unique index if not exists pharmacy_invites_open
  on public.pharmacy_invites (pharmacy_id, lower(email)) where accepted_at is null;
create index if not exists pharmacy_invites_email_open on public.pharmacy_invites (lower(email)) where accepted_at is null;
create index if not exists pharmacy_invites_branch_idx on public.pharmacy_invites (branch_id);
create index if not exists pharmacy_invites_invited_by_idx on public.pharmacy_invites (invited_by);

alter table public.pharmacy_invites enable row level security;
revoke all on public.pharmacy_invites from anon;
revoke insert, update on public.pharmacy_invites from authenticated;

drop policy if exists invites_select on public.pharmacy_invites;
create policy invites_select on public.pharmacy_invites for select to authenticated
  using (private.has_role(pharmacy_id, '{owner,manager}'));
drop policy if exists invites_delete on public.pharmacy_invites;
create policy invites_delete on public.pharmacy_invites for delete to authenticated
  using (private.has_role(pharmacy_id, '{owner}'));

-- ---------------------------------------------------------------------------
-- add_staff_member: owner-only. Returns {status: added | reactivated | invited}.
-- ---------------------------------------------------------------------------
create or replace function public.add_staff_member(
  p_pharmacy_id uuid, p_email text, p_role public.member_role,
  p_full_name text default null, p_branch_id uuid default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_email text := lower(trim(p_email));
  v_profile public.profiles;
  v_member public.pharmacy_members;
begin
  perform private.require_role(p_pharmacy_id, '{owner}');
  if p_role is null or p_role = 'owner' then
    raise exception 'Staff can be added as manager, pharmacist or cashier' using errcode = '22023';
  end if;
  if v_email is null or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then
    raise exception 'Enter a valid email address' using errcode = '22023';
  end if;
  if p_branch_id is not null and not exists (
       select 1 from public.branches where id = p_branch_id and pharmacy_id = p_pharmacy_id and is_active) then
    raise exception 'Branch not found in this pharmacy' using errcode = 'P0002';
  end if;

  select * into v_profile from public.profiles where lower(email) = v_email;

  if found then
    select * into v_member from public.pharmacy_members
     where pharmacy_id = p_pharmacy_id and user_id = v_profile.id;
    if found then
      if v_member.is_active then
        raise exception '% is already a member of this pharmacy', v_email using errcode = '23505';
      end if;
      update public.pharmacy_members set is_active = true, role = p_role, branch_id = p_branch_id
       where id = v_member.id;
      return jsonb_build_object('status', 'reactivated', 'email', v_email);
    end if;
    insert into public.pharmacy_members (pharmacy_id, user_id, role, branch_id, invited_by)
    values (p_pharmacy_id, v_profile.id, p_role, p_branch_id, (select auth.uid()));
    if coalesce(v_profile.full_name, '') = '' and nullif(trim(p_full_name), '') is not null then
      update public.profiles set full_name = trim(p_full_name) where id = v_profile.id;
    end if;
    perform private.audit(p_pharmacy_id, 'member.invite', 'pharmacy_members', v_profile.id::text,
                          jsonb_build_object('email', v_email, 'role', p_role, 'method', 'existing_account'));
    return jsonb_build_object('status', 'added', 'email', v_email);
  end if;

  insert into public.pharmacy_invites (pharmacy_id, email, full_name, role, branch_id, invited_by)
  values (p_pharmacy_id, v_email, nullif(trim(p_full_name), ''), p_role, p_branch_id, (select auth.uid()))
  on conflict (pharmacy_id, lower(email)) where accepted_at is null
  do update set role = excluded.role, branch_id = excluded.branch_id,
                full_name = coalesce(excluded.full_name, public.pharmacy_invites.full_name),
                invited_by = excluded.invited_by, created_at = now();
  perform private.audit(p_pharmacy_id, 'member.invite', 'pharmacy_invites', v_email,
                        jsonb_build_object('email', v_email, 'role', p_role, 'method', 'pending_signup'));
  return jsonb_build_object('status', 'invited', 'email', v_email);
end;
$$;

revoke execute on function public.add_staff_member(uuid, text, public.member_role, text, uuid) from public, anon;
grant execute on function public.add_staff_member(uuid, text, public.member_role, text, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- When a profile is created (sign-up), accept every open invite for its email.
-- ---------------------------------------------------------------------------
create or replace function private.accept_pending_invites()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.pharmacy_members (pharmacy_id, user_id, role, branch_id, invited_by)
  select i.pharmacy_id, new.id, i.role, i.branch_id, i.invited_by
    from public.pharmacy_invites i
    join public.pharmacies p on p.id = i.pharmacy_id
   where lower(i.email) = lower(new.email) and i.accepted_at is null
  on conflict (pharmacy_id, user_id) do nothing;

  update public.pharmacy_invites set accepted_at = now()
   where lower(email) = lower(new.email) and accepted_at is null;
  return new;
end;
$$;

drop trigger if exists profiles_accept_invites on public.profiles;
create trigger profiles_accept_invites after insert on public.profiles
  for each row execute function private.accept_pending_invites();

-- Accounts that already exist and have an open invite are linked now.
insert into public.pharmacy_members (pharmacy_id, user_id, role, branch_id, invited_by)
select i.pharmacy_id, pr.id, i.role, i.branch_id, i.invited_by
  from public.pharmacy_invites i
  join public.profiles pr on lower(pr.email) = lower(i.email)
 where i.accepted_at is null
on conflict (pharmacy_id, user_id) do nothing;
update public.pharmacy_invites i set accepted_at = now()
 where accepted_at is null and exists (select 1 from public.profiles pr where lower(pr.email) = lower(i.email));
