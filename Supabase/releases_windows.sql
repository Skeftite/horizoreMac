-- Windows releases: run this once in the same Supabase project the Mac app uses (SQL Editor ▸ New query).
--
-- A separate table from `releases` (which the Mac apps read), so a Mac installer is never offered to a PC
-- and a Windows installer is never offered to a Mac. Installers go in the same public "releases" storage
-- bucket, e.g. Horizore-2.0.0-windows.msi.

create table if not exists public.releases_windows (
    id            bigint generated always as identity primary key,
    -- major.minor.fix, e.g. 2.0.0
    version       text        not null unique check (version ~ '^[0-9]+\.[0-9]+\.[0-9]+$'),
    -- The commits in this version, one per line, shown as a list in the update window
    notes         text        not null default '',
    -- Public link to the installer (.msi) in the "releases" bucket
    download_url  text        not null,
    -- Oldest Windows that can run this version, e.g. 10.0.19041 (leave empty for no limit)
    min_os        text        check (min_os is null or min_os ~ '^[0-9]+(\.[0-9]+){0,3}$'),
    published     boolean     not null default false,
    published_at  timestamptz not null default now()
);

alter table public.releases_windows enable row level security;

drop policy if exists "Anyone can read published Windows releases" on public.releases_windows;
create policy "Anyone can read published Windows releases"
    on public.releases_windows
    for select
    to anon, authenticated
    using (published);

-- Tell running copies the moment a release is published
do $$
begin
    alter publication supabase_realtime add table public.releases_windows;
exception
    when duplicate_object then null;
end $$;
