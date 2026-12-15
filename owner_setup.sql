-- MUKAMA BIZSOL OWNER SCREEN: run ONCE in Supabase > SQL Editor, AFTER setup.sql.
-- Before running, change CHANGE_ME@example.com in the last section to YOUR owner email.

alter table public.businesses add column if not exists status text not null default 'pending' check (status in ('pending','active','suspended'));
alter table public.businesses add column if not exists paid_until date;
-- Businesses that already exist (tests) get 30 days so they are not locked out:
update public.businesses set status='active', paid_until=current_date+30 where status='pending' and paid_until is null;

create table public.platform_owners(user_id uuid primary key references auth.users on delete cascade);
create table public.app_settings(id int primary key default 1 check (id=1), price numeric not null default 10000, pay_to text not null default '');
insert into public.app_settings default values on conflict do nothing;
create table public.payments(
 id uuid primary key default gen_random_uuid(),
 business_id uuid not null references public.businesses on delete cascade,
 reference text not null, phone text not null default '', months int not null, amount numeric not null,
 status text not null default 'pending' check (status in ('pending','approved','rejected')),
 created_at timestamptz not null default now(), decided_at timestamptz);
create unique index payments_ref_once on public.payments(lower(reference));

create function public.is_owner() returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from platform_owners where user_id=auth.uid()) $$;
create function public.biz_ok() returns boolean language sql stable security definer set search_path=public as
$$ select coalesce((select b.status='active' and b.paid_until>=current_date from businesses b where b.id=my_biz()),false) $$;

alter table public.platform_owners enable row level security;   -- no policies: nobody can read it directly
alter table public.app_settings enable row level security;
alter table public.payments enable row level security;
create policy set_sel on app_settings for select to authenticated using (true);
create policy pay_sel on payments for select using (is_owner() or (business_id=my_biz() and my_role()='director'));
create policy biz_owner on businesses for select using (is_owner());   -- owner sees business names only, never their records
create policy prof_owner on profiles for select using (is_owner());
revoke all on platform_owners from anon, authenticated;
revoke all on app_settings, payments from anon;
revoke insert,update,delete on app_settings, payments from authenticated;

-- Recording is locked unless the business is approved and paid up (reading stays open).
drop policy rec_ins on records; drop policy rec_upd on records; drop policy rec_del on records;
drop policy stk_ins on stock;   drop policy stk_upd on stock;   drop policy stk_del on stock;
create policy rec_ins on records for insert with check (business_id=my_biz() and created_by=auth.uid() and has_perm('money') and biz_ok());
create policy rec_upd on records for update using (business_id=my_biz() and has_perm('edit') and biz_ok()) with check (business_id=my_biz());
create policy rec_del on records for delete using (business_id=my_biz() and has_perm('edit') and biz_ok());
create policy stk_ins on stock for insert with check (business_id=my_biz() and created_by=auth.uid() and has_perm('stock') and biz_ok());
create policy stk_upd on stock for update using (business_id=my_biz() and has_perm('edit') and biz_ok()) with check (business_id=my_biz());
create policy stk_del on stock for delete using (business_id=my_biz() and has_perm('edit') and biz_ok());

create function public.submit_payment(p_ref text,p_phone text,p_months int) returns void
language plpgsql security definer set search_path=public as $$
begin
 if coalesce(my_role(),'')<>'director' then raise exception 'Only the Director can submit payments'; end if;
 if p_months not in (1,3,6,12) then raise exception 'Choose 1, 3, 6 or 12 months'; end if;
 if length(trim(p_ref))<4 then raise exception 'Enter the transaction reference'; end if;
 insert into payments(business_id,reference,phone,months,amount)
 values (my_biz(),trim(p_ref),trim(p_phone),p_months,(select price from app_settings where id=1)*p_months);
end $$;

create function public.approve_payment(p_id uuid) returns void language plpgsql security definer set search_path=public as $$
declare pay payments;
begin
 if not is_owner() then raise exception 'Owner only'; end if;
 select * into pay from payments where id=p_id and status='pending' for update;
 if not found then raise exception 'Payment is not waiting'; end if;
 update payments set status='approved', decided_at=now() where id=p_id;
 update businesses set paid_until=(greatest(coalesce(paid_until,current_date),current_date)+make_interval(months=>pay.months))::date,
   status=case when status='suspended' then status else 'active' end where id=pay.business_id;
end $$;

create function public.reject_payment(p_id uuid) returns void language plpgsql security definer set search_path=public as $$
begin
 if not is_owner() then raise exception 'Owner only'; end if;
 update payments set status='rejected', decided_at=now() where id=p_id and status='pending';
end $$;

create function public.approve_business(p_id uuid,p_days int) returns void language plpgsql security definer set search_path=public as $$
begin
 if not is_owner() then raise exception 'Owner only'; end if;
 update businesses set status='active', paid_until=greatest(coalesce(paid_until,current_date),current_date)+greatest(p_days,0) where id=p_id;
end $$;

create function public.set_business_status(p_id uuid,p_status text) returns void language plpgsql security definer set search_path=public as $$
begin
 if not is_owner() then raise exception 'Owner only'; end if;
 if p_status not in ('active','suspended') then raise exception 'Bad status'; end if;
 update businesses set status=p_status where id=p_id;
end $$;

create function public.set_price(p_price numeric,p_pay_to text) returns void language plpgsql security definer set search_path=public as $$
begin
 if not is_owner() then raise exception 'Owner only'; end if;
 if p_price<1000 then raise exception 'Price must be at least 1000'; end if;
 update app_settings set price=p_price, pay_to=coalesce(p_pay_to,'') where id=1;
end $$;

revoke execute on all functions in schema public from public, anon;
grant execute on function is_owner,biz_ok,submit_payment,approve_payment,reject_payment,approve_business,set_business_status,set_price to authenticated;
alter publication supabase_realtime add table payments, app_settings;

-- OWNER ACCOUNT. First create the user: Supabase > Authentication > Users > Add user
-- (your email + a strong password, tick "Auto Confirm User"). Then edit the email below and run:
insert into public.platform_owners(user_id) select id from auth.users where email='CHANGE_ME@example.com';
