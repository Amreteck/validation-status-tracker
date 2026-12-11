-- Validation status tracker: database for Supabase.
-- Run once in the project's SQL Editor. Safe to run again: data is kept.
--
-- Roles
--   pending  signed up but not approved yet: no access to the tracker
--   viewer   reads the tracker
--   editor   reads and changes the tracker
--   admin    editor rights, plus approves users, sets roles and invites people
--
-- Access for a new person: an admin adds their email to "invites" with a role.
-- When that person creates an account with the same email, they get that role.
-- Anyone else who signs up stays "pending" until an admin approves them.
-- The very first account created when no admin exists becomes the admin.

create schema if not exists private;

-- ---------- tables ----------
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  email text not null,
  role text not null default 'pending' check (role in ('pending', 'viewer', 'editor', 'admin')),
  created_at timestamptz not null default now(),
  role_changed_at timestamptz,
  role_changed_by uuid references auth.users (id) on delete set null
);

create table if not exists public.invites (
  email text primary key check (email = lower(trim(email)) and email like '%_@_%'),
  role text not null check (role in ('viewer', 'editor', 'admin')),
  invited_by uuid references auth.users (id) on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);

-- The whole tracker is one JSON document, the same shape the page uses.
create table if not exists public.tracker (
  id smallint primary key default 1 check (id = 1),
  data jsonb not null check (jsonb_typeof(data) = 'object'),
  version integer not null default 1,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id) on delete set null
);

-- ---------- helpers ----------
-- The signed-in user's role ('pending' when there is no profile).
create or replace function private.my_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((select role from public.profiles where id = auth.uid()), 'pending')
$$;
revoke all on function private.my_role() from public, anon;
grant usage on schema private to authenticated;
grant execute on function private.my_role() to authenticated;

-- Creates the profile when someone signs up, with the invited role if any.
create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  e text := lower(trim(coalesce(new.email, '')));
  r text;
begin
  select role into r from public.invites where email = e;
  if r is not null then
    delete from public.invites where email = e;
  elsif not exists (select 1 from public.profiles where role = 'admin') then
    r := 'admin';
  else
    r := 'pending';
  end if;
  insert into public.profiles (id, email, role) values (new.id, e, r)
  on conflict (id) do nothing;
  return new;
end;
$$;
revoke all on function private.handle_new_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.handle_new_user();

-- Stamps who changed a role and when.
create or replace function private.stamp_role_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.role is distinct from old.role then
    new.role_changed_at := now();
    new.role_changed_by := auth.uid();
  end if;
  return new;
end;
$$;
drop trigger if exists profiles_stamp_role on public.profiles;
create trigger profiles_stamp_role
  before update on public.profiles
  for each row execute function private.stamp_role_change();

-- Saves the tracker. Editors and admins only. p_version must be the version
-- the page loaded; if someone saved in between, nothing is saved and the call
-- fails with "conflict" so the page can load the newer version.
create or replace function public.save_tracker(p_data jsonb, p_version integer)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v integer;
begin
  if private.my_role() not in ('editor', 'admin') then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if jsonb_typeof(p_data) <> 'object'
     or jsonb_typeof(p_data -> 'docs') <> 'array'
     or jsonb_typeof(p_data -> 'equipment') <> 'array'
     or jsonb_typeof(p_data -> 'groups') <> 'array' then
    raise exception 'not tracker data' using errcode = '22023';
  end if;
  if octet_length(p_data::text) > 2000000 then
    raise exception 'tracker data too large' using errcode = '54000';
  end if;
  if p_version = 0 then
    insert into public.tracker (id, data, version, updated_at, updated_by)
    values (1, p_data, 1, now(), auth.uid())
    on conflict (id) do nothing
    returning version into v;
  else
    update public.tracker
       set data = p_data, version = version + 1, updated_at = now(), updated_by = auth.uid()
     where id = 1 and version = p_version
    returning version into v;
  end if;
  if v is null then
    raise exception 'conflict' using errcode = '40001';
  end if;
  return v;
end;
$$;
revoke all on function public.save_tracker(jsonb, integer) from public, anon;
grant execute on function public.save_tracker(jsonb, integer) to authenticated;

-- ---------- access ----------
revoke all on public.profiles, public.invites, public.tracker from anon, authenticated;
grant select on public.profiles to authenticated;
grant update (role) on public.profiles to authenticated;
grant select, insert, delete on public.invites to authenticated;
grant select on public.tracker to authenticated;

alter table public.profiles enable row level security;
alter table public.invites enable row level security;
alter table public.tracker enable row level security;

-- Profiles: you see your own; admins see everyone.
drop policy if exists "Read own profile or all as admin" on public.profiles;
create policy "Read own profile or all as admin" on public.profiles
  for select to authenticated
  using (id = (select auth.uid()) or (select private.my_role()) = 'admin');

-- Only admins change roles, and never their own (so an admin cannot lock
-- everyone out by mistake).
drop policy if exists "Admins change other people's roles" on public.profiles;
create policy "Admins change other people's roles" on public.profiles
  for update to authenticated
  using ((select private.my_role()) = 'admin' and id <> (select auth.uid()))
  with check ((select private.my_role()) = 'admin' and id <> (select auth.uid()));

-- Invites: admins only.
drop policy if exists "Admins read invites" on public.invites;
create policy "Admins read invites" on public.invites
  for select to authenticated using ((select private.my_role()) = 'admin');
drop policy if exists "Admins add invites" on public.invites;
create policy "Admins add invites" on public.invites
  for insert to authenticated with check ((select private.my_role()) = 'admin');
drop policy if exists "Admins remove invites" on public.invites;
create policy "Admins remove invites" on public.invites
  for delete to authenticated using ((select private.my_role()) = 'admin');

-- Tracker: approved users read it. Changes go through save_tracker().
drop policy if exists "Approved users read the tracker" on public.tracker;
create policy "Approved users read the tracker" on public.tracker
  for select to authenticated
  using ((select private.my_role()) in ('viewer', 'editor', 'admin'));
