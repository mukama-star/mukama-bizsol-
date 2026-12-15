-- MUKAMA BIZSOL OFFLINE ENTRY: run ONCE in Supabase > SQL Editor, after setup.sql and owner_setup.sql.
-- Entries typed offline keep the time they were typed. The server also stamps when they arrived,
-- so the Director can see which entries were made offline and cannot be fooled by a wrong phone clock.
alter table public.records add column if not exists synced_at timestamptz not null default now();
alter table public.stock   add column if not exists synced_at timestamptz not null default now();

create function public.stamp_sync() returns trigger language plpgsql as $$
begin
 new.synced_at := now();
 if new.created_at is null or new.created_at > now() + interval '5 minutes' then new.created_at := now(); end if;
 return new;
end $$;
create trigger rec_sync before insert on public.records for each row execute function public.stamp_sync();
create trigger stk_sync before insert on public.stock   for each row execute function public.stamp_sync();
