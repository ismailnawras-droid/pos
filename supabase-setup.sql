-- Point of sale: Supabase setup
-- Run this once in your Supabase project: SQL Editor > New query > paste > Run.
-- It is safe to run again.

-- One table per kind of record. Each row keeps its fields in "data" (JSON),
-- so the app can add fields later without database changes.
do $$
declare t text;
begin
  foreach t in array array['products','customers','sales','orders','adjust','expenses','config'] loop
    execute format($f$
      create table if not exists public.%I (
        id text primary key,
        owner uuid not null default auth.uid() references auth.users(id) on delete cascade,
        data jsonb not null,
        ts bigint generated always as (coalesce((data->>'ts')::bigint, 0)) stored,
        updated_at timestamptz not null default now()
      )$f$, t);
    execute format('create index if not exists %I on public.%I (owner, ts)', t || '_owner_ts', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "owner full access" on public.%I', t);
    execute format($f$create policy "owner full access" on public.%I
      for all to authenticated using (owner = auth.uid()) with check (owner = auth.uid())$f$, t);
    -- live updates between your devices
    begin
      execute format('alter publication supabase_realtime add table public.%I', t);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;

-- Table permissions for your signed-in account (newer Supabase projects need this).
grant usage on schema public to authenticated;
grant select, insert, update, delete on table
  public.products, public.customers, public.sales, public.orders, public.adjust, public.expenses, public.config
  to authenticated;
revoke all on table
  public.products, public.customers, public.sales, public.orders, public.adjust, public.expenses, public.config
  from anon;

-- No public access: remove the catalogue views if an earlier version created them.
drop view if exists public.catalogue;
drop view if exists public.shop_info;

-- Product photos (private storage)
-- Creates a private storage folder for product photos. Only you (signed in) can see or change them.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('product-images', 'product-images', false, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false;

drop policy if exists "pos photos read"   on storage.objects;
drop policy if exists "pos photos insert" on storage.objects;
drop policy if exists "pos photos update" on storage.objects;
drop policy if exists "pos photos delete" on storage.objects;

create policy "pos photos read" on storage.objects for select to authenticated
  using (bucket_id = 'product-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "pos photos insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'product-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "pos photos update" on storage.objects for update to authenticated
  using (bucket_id = 'product-images' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "pos photos delete" on storage.objects for delete to authenticated
  using (bucket_id = 'product-images' and (storage.foldername(name))[1] = auth.uid()::text);
