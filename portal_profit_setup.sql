-- MUKAMA BIZSOL MEMBER PORTAL + PROFIT: run ONCE in Supabase > SQL Editor,
-- after setup.sql, owner_setup.sql, offline_setup.sql and sacco_setup.sql.

-- ===== 1. Cost price per item (shops and other businesses) =====
alter table public.records add column if not exists item text not null default '';
alter table public.records add column if not exists qty numeric check (qty>0);
alter table public.records add column if not exists unit_cost numeric check (unit_cost>=0);
-- Managers see profit by default; cashiers and store keepers do not. The Director can change this in Settings.
alter table public.businesses alter column perms set default
 '{"manager":{"seeAll":1,"edit":1,"reports":1,"staff":1,"log":0,"money":1,"stock":1,"profit":1},"cashier":{"seeAll":0,"edit":0,"reports":0,"staff":0,"log":0,"money":1,"stock":0,"profit":0},"storekeeper":{"seeAll":0,"edit":0,"reports":0,"staff":0,"log":0,"money":0,"stock":1,"profit":0}}';
update public.businesses set perms=jsonb_set(jsonb_set(jsonb_set(perms,'{manager,profit}','1'),'{cashier,profit}','0'),'{storekeeper,profit}','0') where type='general';

-- ===== 2. Member login for SACCO members =====
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('cashier','storekeeper','manager','director','member'));
alter table public.profiles add column if not exists member_id uuid unique references public.members;

create function public.my_member() returns uuid language sql stable security definer set search_path=public as
$$ select member_id from profiles where id=auth.uid() and active $$;
create function public.loan_is_mine(p_loan uuid) returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from loans where id=p_loan and member_id=my_member()) $$;

-- A member can read only their own member row, savings, loans and loan payments, and no other people.
drop policy prof_sel on profiles;
create policy prof_sel on profiles for select using (business_id=my_biz() and (my_role()<>'member' or id=auth.uid()));
drop policy mem_sel on members;
create policy mem_sel on members for select using (business_id=my_biz() and (sacco_view() or id=my_member()));
drop policy sav_sel on savings_tx;
create policy sav_sel on savings_tx for select using (business_id=my_biz() and (sacco_view() or member_id=my_member()));
drop policy loan_sel on loans;
create policy loan_sel on loans for select using (business_id=my_biz() and (sacco_view() or member_id=my_member()));
drop policy ltx_sel on loan_tx;
create policy ltx_sel on loan_tx for select using (business_id=my_biz() and (sacco_view() or loan_is_mine(loan_id)));

create function public.add_member_login(p_id uuid,p_member uuid) returns void
language plpgsql security definer set search_path=public as $$
declare m members;
begin
 if my_biz() is null or not has_perm('members') then raise exception 'Not allowed'; end if;
 select * into m from members where id=p_member and business_id=my_biz();
 if not found then raise exception 'Member not found'; end if;
 if exists(select 1 from profiles where member_id=p_member) then raise exception 'This member already has a login'; end if;
 if not exists(select 1 from auth.users where id=p_id) then raise exception 'Account not found'; end if;
 insert into profiles(id,business_id,name,username,role,must_change,member_id) values (p_id,my_biz(),m.name,lower(m.member_no),'member',true,p_member);
end $$;

create or replace function public.can_manage(p_id uuid) returns boolean language sql stable security definer set search_path=public as
$$ select p_id<>auth.uid() and exists(select 1 from profiles t where t.id=p_id and t.business_id=my_biz()
   and (my_role()='director' or (has_perm('staff') and t.role in ('cashier','storekeeper')) or (has_perm('members') and t.role='member'))) $$;

create or replace function public.add_staff(p_id uuid,p_name text,p_username text,p_role text) returns void
language plpgsql security definer set search_path=public as $$
begin
 if my_biz() is null then raise exception 'Not allowed'; end if;
 if p_role not in ('cashier','storekeeper','manager','director') then raise exception 'Bad role'; end if;
 if not (my_role()='director' or (has_perm('staff') and p_role in ('cashier','storekeeper'))) then raise exception 'Your role cannot add this kind of person'; end if;
 if not exists(select 1 from auth.users where id=p_id) then raise exception 'Account not found'; end if;
 insert into profiles(id,business_id,name,username,role,must_change) values (p_id,my_biz(),p_name,lower(p_username),p_role,true);
end $$;

-- Interest and principal paid so far on one loan (oldest instalment first, penalties first). Internal use only.
create function public.loan_split(p_loan uuid,out ip numeric,out pp numeric) language plpgsql stable security definer set search_path=public as $$
declare l loans; rep numeric; pen numeric; rem numeric; k int; tot numeric; i_k numeric; pb numeric; ib numeric; take numeric; a numeric; r numeric;
begin
 ip:=0; pp:=0;
 select * into l from loans where id=p_loan;
 if l.total_due is null then return; end if;
 select coalesce(sum(amount) filter (where kind='repayment'),0), coalesce(sum(amount) filter (where kind='penalty'),0) into rep,pen from loan_tx where loan_id=p_loan;
 rem:=rep-least(rep,pen); pb:=l.principal; ib:=l.total_due-l.principal; r:=l.rate/100;
 for k in 1..l.term loop
  tot:=case when k=l.term then l.total_due-l.installment*(l.term-1) else l.installment end;
  if l.method='flat' then i_k:=case when k=l.term then ib else round((l.total_due-l.principal)/l.term) end; ib:=ib-i_k;
  else i_k:=case when k=l.term then tot-pb else round(pb*r) end; end if;
  pb:=pb-(tot-i_k);
  take:=least(rem,tot); rem:=rem-take; a:=least(take,i_k); ip:=ip+a; pp:=pp+take-a;
 end loop;
end $$;
revoke execute on function public.loan_split(uuid) from public, anon, authenticated;

-- Whole-SACCO totals for any signed-in person of that SACCO. Totals only, never other people's accounts.
create function public.sacco_totals() returns json language plpgsql stable security definer set search_path=public as $$
declare b uuid:=my_biz();
begin
 if b is null then raise exception 'Not allowed'; end if;
 return json_build_object(
  'members',(select count(*) from members where business_id=b and status='active'),
  'savings',(select coalesce(sum(case kind when 'deposit' then amount else -amount end),0) from savings_tx where business_id=b and product='savings'),
  'shares',(select coalesce(sum(amount),0) from savings_tx where business_id=b and product='shares'),
  'paid_out',(select coalesce(sum(principal),0) from loans where business_id=b and status in ('active','cleared','written_off')),
  'active_loans',(select count(*) from loans where business_id=b and status='active'),
  'outstanding',(select coalesce(sum(l.principal-s.pp),0) from loans l, lateral loan_split(l.id) s where l.business_id=b and l.status='active'),
  'interest',(select coalesce(sum(s.ip),0) from loans l, lateral loan_split(l.id) s where l.business_id=b and l.status in ('active','cleared','written_off')));
end $$;

revoke execute on all functions in schema public from public, anon;
grant execute on function my_member,loan_is_mine,add_member_login,can_manage,add_staff,sacco_totals to authenticated;
