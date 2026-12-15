-- MUKAMA BIZSOL: run this ONCE in Supabase > SQL Editor > New query > Run.
create extension if not exists pgcrypto with schema extensions;

create table public.businesses(
 id uuid primary key default gen_random_uuid(),
 code text unique not null check (code ~ '^[a-z0-9]{3,20}$'),
 name text not null,
 categories jsonb not null default '["Poultry farming","Crop farming","Goat farming","Retail / shop","Restaurant / food business"]',
 perms jsonb not null default '{"manager":{"seeAll":1,"edit":1,"reports":1,"staff":1,"log":0,"money":1,"stock":1},"cashier":{"seeAll":0,"edit":0,"reports":0,"staff":0,"log":0,"money":1,"stock":0},"storekeeper":{"seeAll":0,"edit":0,"reports":0,"staff":0,"log":0,"money":0,"stock":1}}',
 created_at timestamptz not null default now());
create table public.profiles(
 id uuid primary key references auth.users on delete cascade,
 business_id uuid not null references public.businesses on delete cascade,
 name text not null, username text not null,
 role text not null check (role in ('cashier','storekeeper','manager','director')),
 active boolean not null default true, must_change boolean not null default false,
 unique(business_id,username));
create table public.records(
 id uuid primary key default gen_random_uuid(),
 business_id uuid not null references public.businesses on delete cascade,
 cat text not null, kind text not null check (kind in ('Income','Expense')),
 amount numeric not null check (amount>0), descr text not null default '',
 created_by uuid not null references public.profiles, created_at timestamptz not null default now());
create table public.stock(
 id uuid primary key default gen_random_uuid(),
 business_id uuid not null references public.businesses on delete cascade,
 cat text not null, item text not null, qty numeric not null check (qty>0), unit text not null,
 source text not null default '', cost numeric not null default 0, note text not null default '',
 created_by uuid not null references public.profiles, created_at timestamptz not null default now());
create table public.activity(
 id uuid primary key default gen_random_uuid(),
 business_id uuid not null references public.businesses on delete cascade,
 text text not null, by_name text, created_at timestamptz not null default now());
create index on public.records(business_id,created_at desc);
create index on public.stock(business_id,created_at desc);
create index on public.activity(business_id,created_at desc);

-- Who is the signed-in person, and what may their role do?
create function public.my_biz() returns uuid language sql stable security definer set search_path=public as
$$ select business_id from profiles where id=auth.uid() and active $$;
create function public.my_role() returns text language sql stable security definer set search_path=public as
$$ select role from profiles where id=auth.uid() and active $$;
create function public.has_perm(p text) returns boolean language sql stable security definer set search_path=public as
$$ select coalesce((select x.role='director' or coalesce((b.perms->x.role->>p)::int,0)=1
   from profiles x join businesses b on b.id=x.business_id where x.id=auth.uid() and x.active),false) $$;

alter table public.businesses enable row level security;
alter table public.profiles enable row level security;
alter table public.records enable row level security;
alter table public.stock enable row level security;
alter table public.activity enable row level security;

create policy biz_sel on businesses for select using (id=my_biz());
create policy biz_upd on businesses for update using (id=my_biz() and my_role()='director') with check (id=my_biz());
create policy prof_sel on profiles for select using (business_id=my_biz());
-- Records: everyone sees their own; "See all" roles see everyone's, live. Only roles with the permission can add.
create policy rec_sel on records for select using (business_id=my_biz() and (has_perm('seeAll') or created_by=auth.uid()));
create policy rec_ins on records for insert with check (business_id=my_biz() and created_by=auth.uid() and has_perm('money'));
create policy rec_upd on records for update using (business_id=my_biz() and has_perm('edit')) with check (business_id=my_biz());
create policy rec_del on records for delete using (business_id=my_biz() and has_perm('edit'));
create policy stk_sel on stock for select using (business_id=my_biz() and (has_perm('seeAll') or created_by=auth.uid()));
create policy stk_ins on stock for insert with check (business_id=my_biz() and created_by=auth.uid() and has_perm('stock'));
create policy stk_upd on stock for update using (business_id=my_biz() and has_perm('edit')) with check (business_id=my_biz());
create policy stk_del on stock for delete using (business_id=my_biz() and has_perm('edit'));
create policy act_sel on activity for select using (business_id=my_biz() and has_perm('log'));
create policy act_ins on activity for insert with check (business_id=my_biz());

revoke all on businesses,profiles,records,stock,activity from anon;
revoke insert,update,delete on profiles from authenticated;
revoke insert,update,delete on businesses from authenticated;
grant update(name,categories,perms) on businesses to authenticated;

create function public.activity_name() returns trigger language plpgsql security definer set search_path=public as
$$ begin new.by_name=(select name from profiles where id=auth.uid()); return new; end $$;
create trigger act_name before insert on activity for each row execute function activity_name();

-- Account actions that need extra checks run as functions.
create function public.create_business(p_code text,p_name text,p_full_name text,p_username text) returns uuid
language plpgsql security definer set search_path=public as $$
declare b uuid; begin
 if auth.uid() is null then raise exception 'Not signed in'; end if;
 if exists(select 1 from profiles where id=auth.uid()) then raise exception 'Already in a business'; end if;
 insert into businesses(code,name) values (lower(p_code),p_name) returning id into b;
 insert into profiles(id,business_id,name,username,role) values (auth.uid(),b,p_full_name,lower(p_username),'director');
 return b; end $$;

create function public.add_staff(p_id uuid,p_name text,p_username text,p_role text) returns void
language plpgsql security definer set search_path=public as $$
begin
 if my_biz() is null then raise exception 'Not allowed'; end if;
 if not (my_role()='director' or (has_perm('staff') and p_role in ('cashier','storekeeper'))) then raise exception 'Your role cannot add this kind of person'; end if;
 if not exists(select 1 from auth.users where id=p_id) then raise exception 'Account not found'; end if;
 insert into profiles(id,business_id,name,username,role,must_change) values (p_id,my_biz(),p_name,lower(p_username),p_role,true);
end $$;

create function public.can_manage(p_id uuid) returns boolean language sql stable security definer set search_path=public as
$$ select p_id<>auth.uid() and exists(select 1 from profiles t where t.id=p_id and t.business_id=my_biz()
   and (my_role()='director' or (has_perm('staff') and t.role in ('cashier','storekeeper')))) $$;

create function public.set_active(p_id uuid,p_active boolean) returns void
language plpgsql security definer set search_path=public as $$
begin
 if not can_manage(p_id) then raise exception 'Not allowed'; end if;
 if not p_active and (select role from profiles where id=p_id)='director'
    and (select count(*) from profiles where business_id=my_biz() and role='director' and active)<=1
 then raise exception 'You cannot switch off the last Director'; end if;
 update profiles set active=p_active where id=p_id;
end $$;

create function public.reset_password(p_id uuid,p_pw text) returns void
language plpgsql security definer set search_path=public,extensions,auth as $$
begin
 if not can_manage(p_id) then raise exception 'Not allowed'; end if;
 if length(p_pw)<6 then raise exception 'Password too short'; end if;
 update auth.users set encrypted_password=crypt(p_pw,gen_salt('bf')) where id=p_id;
 update profiles set must_change=true where id=p_id;
end $$;

create function public.clear_must_change() returns void language sql security definer set search_path=public as
$$ update profiles set must_change=false where id=auth.uid() $$;

revoke execute on all functions in schema public from public, anon;
grant execute on function create_business,add_staff,set_active,reset_password,clear_must_change,my_biz,my_role,has_perm,can_manage to authenticated;

-- Live updates: changes appear on other people's screens straight away, still limited by the rules above.
alter publication supabase_realtime add table businesses,profiles,records,stock,activity;
