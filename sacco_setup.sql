-- MUKAMA BIZSOL SACCO / MICROFINANCE TYPE: run ONCE in Supabase > SQL Editor,
-- after setup.sql, owner_setup.sql and offline_setup.sql.

alter table public.businesses add column if not exists type text not null default 'general' check (type in ('general','sacco'));
alter table public.businesses add column if not exists rules jsonb not null default '{"rate":2,"method":"reducing","feePct":1,"loanMultiple":3,"minBalance":0}';
grant update(rules) on public.businesses to authenticated;

create table public.members(
 id uuid primary key default gen_random_uuid(),
 business_id uuid not null references public.businesses on delete cascade,
 member_no text not null,
 name text not null, phone text not null default '', id_no text not null default '',
 address text not null default '', occupation text not null default '',
 kin_name text not null default '', kin_phone text not null default '',
 status text not null default 'active' check (status in ('active','inactive')),
 joined_on date not null default current_date,
 created_by uuid not null references public.profiles, created_at timestamptz not null default now(),
 unique(business_id,member_no));
create table public.savings_tx(
 id uuid primary key default gen_random_uuid(),
 business_id uuid not null references public.businesses on delete cascade,
 member_id uuid not null references public.members,
 product text not null check (product in ('savings','shares')),
 kind text not null check (kind in ('deposit','withdrawal')),
 amount numeric not null check (amount>0), note text not null default '',
 created_by uuid not null references public.profiles, created_at timestamptz not null default now());
create table public.loans(
 id uuid primary key default gen_random_uuid(),
 business_id uuid not null references public.businesses on delete cascade,
 member_id uuid not null references public.members,
 principal numeric not null check (principal>0),
 rate numeric not null check (rate>=0),            -- percent per month
 method text not null check (method in ('flat','reducing')),
 term int not null check (term between 1 and 60),  -- months, monthly instalments
 fee numeric not null default 0,
 purpose text not null default '', security text not null default '',
 guarantor text not null default '', guarantor_phone text not null default '',
 status text not null default 'pending' check (status in ('pending','active','cleared','rejected','written_off')),
 note text not null default '',
 total_due numeric, installment numeric, disbursed_on date,
 applied_by uuid not null references public.profiles, decided_by uuid references public.profiles,
 created_at timestamptz not null default now());
create table public.loan_tx(
 id uuid primary key default gen_random_uuid(),
 business_id uuid not null references public.businesses on delete cascade,
 loan_id uuid not null references public.loans,
 kind text not null check (kind in ('disbursement','fee','repayment','penalty')),
 amount numeric not null check (amount>0), note text not null default '',
 created_by uuid not null references public.profiles, created_at timestamptz not null default now());
create index on public.savings_tx(member_id,created_at);
create index on public.loan_tx(loan_id,created_at);
create index on public.loans(business_id,member_id);

create view public.member_balances with (security_invoker=true) as
 select m.id as member_id,
  coalesce(sum(case when s.product='savings' then case s.kind when 'deposit' then s.amount else -s.amount end end),0) as savings,
  coalesce(sum(case when s.product='shares' then s.amount end),0) as shares
 from public.members m left join public.savings_tx s on s.member_id=m.id group by m.id;
create view public.loan_balances with (security_invoker=true) as
 select l.id as loan_id,
  coalesce(sum(case when t.kind='repayment' then t.amount end),0) as repaid,
  coalesce(sum(case when t.kind='penalty' then t.amount end),0) as penalties
 from public.loans l left join public.loan_tx t on t.loan_id=l.id group by l.id;

create function public.loan_terms(p numeric,r numeric,n int,m text,out total numeric,out inst numeric)
language plpgsql immutable as $$
declare i numeric := r/100;
begin
 if m='flat' then total := p + round(p*i*n); inst := round(total/n);
 elsif i=0 then inst := round(p/n); total := inst*n;
 else inst := round(p*i/(1-power(1+i,-n))); total := inst*n; end if;
end $$;

create function public.sacco_view() returns boolean language sql stable security definer set search_path=public as
$$ select has_perm('members') or has_perm('savings') or has_perm('loans') or has_perm('repay') or has_perm('approveLoan') or has_perm('reports') $$;

alter table public.members enable row level security;
alter table public.savings_tx enable row level security;
alter table public.loans enable row level security;
alter table public.loan_tx enable row level security;
create policy mem_sel on members for select using (business_id=my_biz() and sacco_view());
create policy mem_ins on members for insert with check (business_id=my_biz() and created_by=auth.uid() and has_perm('members') and biz_ok());
create policy mem_upd on members for update using (business_id=my_biz() and has_perm('members') and biz_ok()) with check (business_id=my_biz());
create policy sav_sel on savings_tx for select using (business_id=my_biz() and sacco_view());
create policy sav_ins on savings_tx for insert with check (business_id=my_biz() and created_by=auth.uid() and has_perm('savings') and biz_ok());
create policy loan_sel on loans for select using (business_id=my_biz() and sacco_view());
create policy loan_ins on loans for insert with check (business_id=my_biz() and applied_by=auth.uid() and has_perm('loans') and biz_ok() and status='pending' and total_due is null and disbursed_on is null);
create policy ltx_sel on loan_tx for select using (business_id=my_biz() and sacco_view());
create policy ltx_ins on loan_tx for insert with check (business_id=my_biz() and created_by=auth.uid() and biz_ok()
  and ((kind='repayment' and has_perm('repay')) or (kind='penalty' and has_perm('approveLoan'))));
-- Money ledgers can only be added to, never edited or deleted. Mistakes are corrected with a new entry.
revoke all on members,savings_tx,loans,loan_tx,member_balances,loan_balances from anon;
revoke update,delete on savings_tx,loan_tx,loans from authenticated;
revoke delete on members from authenticated;
grant select on member_balances,loan_balances to authenticated;

create function public.members_no() returns trigger language plpgsql security definer set search_path=public as $$
begin
 perform pg_advisory_xact_lock(hashtext(new.business_id::text));
 new.member_no := 'M'||lpad((select count(*)+1 from members where business_id=new.business_id)::text,4,'0');
 return new;
end $$;
create trigger mem_no before insert on public.members for each row execute function public.members_no();

create function public.savings_check() returns trigger language plpgsql security definer set search_path=public as $$
declare m members; bal numeric; mb numeric;
begin
 select * into m from members where id=new.member_id and business_id=new.business_id for update;
 if not found then raise exception 'Member not found'; end if;
 if m.status<>'active' then raise exception 'This member is inactive'; end if;
 if new.kind='withdrawal' then
  if new.product='shares' then raise exception 'Shares cannot be withdrawn here'; end if;
  select coalesce(sum(case kind when 'deposit' then amount else -amount end),0) into bal from savings_tx where member_id=new.member_id and product='savings';
  mb := coalesce((select (rules->>'minBalance')::numeric from businesses where id=new.business_id),0);
  if bal-new.amount<mb then raise exception 'Not enough savings. Balance is %, minimum to keep is %',bal,mb; end if;
 end if;
 return new;
end $$;
create trigger sav_chk before insert on public.savings_tx for each row execute function public.savings_check();

create function public.loans_check() returns trigger language plpgsql security definer set search_path=public as $$
declare m members; bal numeric; lm numeric; fp numeric;
begin
 select * into m from members where id=new.member_id and business_id=new.business_id for update;
 if not found then raise exception 'Member not found'; end if;
 if m.status<>'active' then raise exception 'This member is inactive'; end if;
 if exists(select 1 from loans where member_id=new.member_id and status in ('pending','active')) then raise exception 'This member already has a pending or active loan'; end if;
 select coalesce(sum(case kind when 'deposit' then amount else -amount end),0) into bal from savings_tx where member_id=new.member_id and product='savings';
 select coalesce((rules->>'loanMultiple')::numeric,0), coalesce((rules->>'feePct')::numeric,0) into lm,fp from businesses where id=new.business_id;
 if lm>0 and new.principal>lm*bal then raise exception 'Loan limit is % times savings. This member can borrow up to %',lm,lm*bal; end if;
 new.fee := round(new.principal*fp/100);
 return new;
end $$;
create trigger loan_chk before insert on public.loans for each row execute function public.loans_check();

create function public.loantx_check() returns trigger language plpgsql security definer set search_path=public as $$
declare l loans; paid numeric; pen numeric;
begin
 select * into l from loans where id=new.loan_id and business_id=new.business_id for update;
 if not found then raise exception 'Loan not found'; end if;
 if new.kind in ('repayment','penalty') then
  if l.status<>'active' then raise exception 'This loan is not active'; end if;
  if new.kind='repayment' then
   select coalesce(sum(amount) filter (where kind='repayment'),0), coalesce(sum(amount) filter (where kind='penalty'),0) into paid,pen from loan_tx where loan_id=new.loan_id;
   if new.amount > l.total_due+pen-paid then raise exception 'Payment is more than the balance of %',l.total_due+pen-paid; end if;
  end if;
 end if;
 return new;
end $$;
create trigger ltx_chk before insert on public.loan_tx for each row execute function public.loantx_check();

create function public.loantx_after() returns trigger language plpgsql security definer set search_path=public as $$
declare l loans; paid numeric; pen numeric;
begin
 if new.kind='repayment' then
  select * into l from loans where id=new.loan_id;
  select coalesce(sum(amount) filter (where kind='repayment'),0), coalesce(sum(amount) filter (where kind='penalty'),0) into paid,pen from loan_tx where loan_id=new.loan_id;
  if paid>=l.total_due+pen then update loans set status='cleared' where id=new.loan_id; end if;
 end if;
 return null;
end $$;
create trigger ltx_aft after insert on public.loan_tx for each row execute function public.loantx_after();

create function public.approve_loan(p_id uuid) returns void language plpgsql security definer set search_path=public as $$
declare l loans; t record;
begin
 if not (has_perm('approveLoan') and biz_ok()) then raise exception 'Not allowed'; end if;
 select * into l from loans where id=p_id and business_id=my_biz() and status='pending' for update;
 if not found then raise exception 'Loan is not waiting for approval'; end if;
 if l.applied_by=auth.uid() and my_role()<>'director' then raise exception 'Someone else must approve a loan you applied for'; end if;
 select * into t from loan_terms(l.principal,l.rate,l.term,l.method);
 update loans set status='active', total_due=t.total, installment=t.inst, disbursed_on=current_date, decided_by=auth.uid() where id=p_id;
 insert into loan_tx(business_id,loan_id,kind,amount,created_by) values (l.business_id,p_id,'disbursement',l.principal,auth.uid());
 if l.fee>0 then insert into loan_tx(business_id,loan_id,kind,amount,note,created_by) values (l.business_id,p_id,'fee',l.fee,'Processing fee deducted at payout',auth.uid()); end if;
end $$;
create function public.reject_loan(p_id uuid,p_note text) returns void language plpgsql security definer set search_path=public as $$
begin
 if not (has_perm('approveLoan') and biz_ok()) then raise exception 'Not allowed'; end if;
 update loans set status='rejected', note=coalesce(p_note,''), decided_by=auth.uid() where id=p_id and business_id=my_biz() and status='pending';
end $$;
create function public.write_off_loan(p_id uuid) returns void language plpgsql security definer set search_path=public as $$
begin
 if not (has_perm('approveLoan') and biz_ok()) then raise exception 'Not allowed'; end if;
 update loans set status='written_off', decided_by=auth.uid() where id=p_id and business_id=my_biz() and status='active';
end $$;

create function public.create_business_v2(p_code text,p_name text,p_full_name text,p_username text,p_type text) returns uuid
language plpgsql security definer set search_path=public as $$
declare b uuid;
begin
 if auth.uid() is null then raise exception 'Not signed in'; end if;
 if exists(select 1 from profiles where id=auth.uid()) then raise exception 'Already in a business'; end if;
 if p_type='sacco' then
  insert into businesses(code,name,type,categories,perms) values (lower(p_code),p_name,'sacco',
   '["Rent","Salaries","Transport","Airtime and internet","Stationery","Other income","Other expense"]',
   '{"manager":{"members":1,"savings":1,"loans":1,"repay":1,"approveLoan":1,"money":1,"reports":1,"seeAll":1,"edit":1,"staff":1,"log":0},
     "cashier":{"members":0,"savings":1,"loans":0,"repay":1,"approveLoan":0,"money":1,"reports":0,"seeAll":0,"edit":0,"staff":0,"log":0},
     "storekeeper":{"members":1,"savings":0,"loans":1,"repay":0,"approveLoan":0,"money":0,"reports":0,"seeAll":0,"edit":0,"staff":0,"log":0}}')
  returning id into b;
 else
  insert into businesses(code,name) values (lower(p_code),p_name) returning id into b;
 end if;
 insert into profiles(id,business_id,name,username,role) values (auth.uid(),b,p_full_name,lower(p_username),'director');
 return b;
end $$;

revoke execute on all functions in schema public from public, anon;
grant execute on function loan_terms,sacco_view,approve_loan,reject_loan,write_off_loan,create_business_v2 to authenticated;
alter publication supabase_realtime add table members,savings_tx,loans,loan_tx;
