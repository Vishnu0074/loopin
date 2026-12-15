-- Loopin cloud-sync foundation.
-- Apply in the Supabase SQL Editor.
-- Metadata only: never store audio, downloads, stream URLs or playback cache.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text,
  display_name text,
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.user_likes (
  user_id uuid not null references auth.users(id) on delete cascade,
  song_id text not null,
  title text not null,
  artist text not null,
  album text,
  artwork_url text,
  duration_seconds integer,
  language text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, song_id)
);

create table if not exists public.playlists (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null,
  description text,
  artwork_url text,
  is_public boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists playlists_user_updated_idx
  on public.playlists(user_id, updated_at desc);

create table if not exists public.playlist_tracks (
  playlist_id uuid not null references public.playlists(id) on delete cascade,
  song_id text not null,
  position integer not null default 0,
  title text not null,
  artist text not null,
  album text,
  artwork_url text,
  duration_seconds integer,
  language text,
  added_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (playlist_id, song_id)
);

create index if not exists playlist_tracks_order_idx
  on public.playlist_tracks(playlist_id, position);

create table if not exists public.listening_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  event_id uuid not null,
  song_id text not null,
  title text not null,
  artist text not null,
  album text,
  artwork_url text,
  duration_seconds integer,
  language text,
  listened_at timestamptz not null,
  created_at timestamptz not null default now(),
  unique (user_id, event_id)
);

create index if not exists listening_history_user_listened_idx
  on public.listening_history(user_id, listened_at desc);

create table if not exists public.user_preferences (
  user_id uuid primary key references auth.users(id) on delete cascade,
  preferences jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

create or replace function public.handle_new_loopin_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, username, display_name, avatar_url)
  values (
    new.id,
    nullif(new.raw_user_meta_data ->> 'username', ''),
    nullif(new.raw_user_meta_data ->> 'display_name', ''),
    nullif(new.raw_user_meta_data ->> 'avatar_url', '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_loopin on auth.users;
create trigger on_auth_user_created_loopin
  after insert on auth.users
  for each row execute procedure public.handle_new_loopin_user();

alter table public.profiles enable row level security;
alter table public.user_likes enable row level security;
alter table public.playlists enable row level security;
alter table public.playlist_tracks enable row level security;
alter table public.listening_history enable row level security;
alter table public.user_preferences enable row level security;

create policy "Users can read their own profile"
  on public.profiles for select to authenticated
  using (id = (select auth.uid()));

create policy "Users can update their own profile"
  on public.profiles for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

create policy "Users manage their own likes"
  on public.user_likes for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "Users manage their own playlists"
  on public.playlists for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "Users manage tracks in their own playlists"
  on public.playlist_tracks for all to authenticated
  using (
    exists (
      select 1 from public.playlists p
      where p.id = playlist_id and p.user_id = (select auth.uid())
    )
  )
  with check (
    exists (
      select 1 from public.playlists p
      where p.id = playlist_id and p.user_id = (select auth.uid())
    )
  );

create policy "Users manage their own listening history"
  on public.listening_history for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "Users manage their own preferences"
  on public.user_preferences for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

grant select, insert, update, delete on public.profiles to authenticated;
grant select, insert, update, delete on public.user_likes to authenticated;
grant select, insert, update, delete on public.playlists to authenticated;
grant select, insert, update, delete on public.playlist_tracks to authenticated;
grant select, insert, update, delete on public.listening_history to authenticated;
grant select, insert, update, delete on public.user_preferences to authenticated;
