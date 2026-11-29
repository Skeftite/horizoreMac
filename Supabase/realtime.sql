-- Run this once if you already ran schema.sql before Realtime was added.
-- It lets running copies of Horizore hear about a new release the moment it is published.
do $$
begin
    alter publication supabase_realtime add table public.releases;
exception
    when duplicate_object then null;   -- already added
end $$;
