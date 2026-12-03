-- WanoMaps members: the smallest profile we need, readable and editable only by its owner.
-- Email and password live in Supabase Auth (auth.users, hashed); projects, photos and tracks stay on
-- the phone and are never uploaded.

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text check (display_name is null or char_length(display_name) <= 80),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table public.profiles is 'One row per member. Owner-only access (RLS). No location or project data.';

alter table public.profiles enable row level security;

-- no access for signed-out clients at all; members may read their row and change only the name
revoke all on table public.profiles from anon, authenticated;
grant select on table public.profiles to authenticated;
grant update (display_name) on table public.profiles to authenticated;

create policy "members read own profile" on public.profiles
  for select to authenticated using ((select auth.uid()) = id);

create policy "members update own profile" on public.profiles
  for update to authenticated using ((select auth.uid()) = id) with check ((select auth.uid()) = id);

-- updated_at maintained by the database
create function public.touch_updated_at() returns trigger
  language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();

-- a profile row is created by the server when someone signs up (email or Google)
create function public.handle_new_member() returns trigger
  language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    left(nullif(coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name', ''), ''), 80)
  );
  return new;
end;
$$;

revoke all on function public.handle_new_member() from public, anon, authenticated;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_member();

-- in-app account deletion (Google Play rule): removes the login and, by cascade, the profile
create function public.delete_my_account() returns void
  language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  delete from auth.users where id = me;
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
revoke all on function public.touch_updated_at() from public, anon, authenticated;

-- (applied as a second migration) Supabase's event-trigger helper that turns RLS on for new tables
-- is not meant to be called over the API
revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
