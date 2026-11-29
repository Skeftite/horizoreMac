-- Horizore update server: run this once in your Supabase project (Dashboard ▸ SQL Editor ▸ New query).
--
-- It creates:
--   • public.releases  — one row per version. The app reads it to see if there is a newer version.
--   • storage bucket "releases" — holds the installer (.pkg) for each version (public download links).
--
-- Anyone (the app, using the public anon key) can READ published releases. Nobody can write through
-- the API: you add releases in the dashboard, which uses your own admin access.

create table if not exists public.releases (
    id            bigint generated always as identity primary key,
    -- major.minor.fix, e.g. 1.4.0
    version       text        not null unique check (version ~ '^[0-9]+\.[0-9]+\.[0-9]+$'),
    -- The commits in this version, one per line, shown as a list in the update window (**bold** works).
    notes         text        not null default '',
    -- Public link to the .pkg in the "releases" bucket
    download_url  text        not null,
    -- Oldest macOS that can run this version, e.g. 27.2 (leave empty for no limit)
    min_macos     text        check (min_macos is null or min_macos ~ '^[0-9]+(\.[0-9]+){0,2}$'),
    -- Only published rows are visible to the app, so you can prepare a release before switching it on
    published     boolean     not null default false,
    published_at  timestamptz not null default now()
);

alter table public.releases enable row level security;

drop policy if exists "Anyone can read published releases" on public.releases;
create policy "Anyone can read published releases"
    on public.releases
    for select
    to anon, authenticated
    using (published);

-- No insert/update/delete policies on purpose: the app can only read.

-- Public bucket for the installers: files can be downloaded by anyone with the link,
-- but only you can upload them (from the dashboard).
insert into storage.buckets (id, name, public)
values ('releases', 'releases', true)
on conflict (id) do update set public = true;

-- Realtime: tell running copies of Horizore the moment a release is published.
-- (Row level security still applies, so only published releases are sent.)
do $$
begin
    alter publication supabase_realtime add table public.releases;
exception
    when duplicate_object then null;   -- already added
end $$;
