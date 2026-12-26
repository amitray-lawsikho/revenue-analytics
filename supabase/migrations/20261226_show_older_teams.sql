-- "Show older teams" (Amit, 26 Dec 2026): revenue can be seen under the team a caller was in when the payment came in.
-- The team of each month comes from MonthwiseTeamList (email first, then name), worked out by the refresh per
-- (raw caller name, month) into rev_hist_team, a small table; revenue_txn itself is not rewritten (free plan, 500 MB).
-- A caller's month missing from MonthwiseTeamList (it starts Jan 2025) = 'Team not recorded' / 'Not recorded'.
-- Direct / Bootcamp / 'Lead details not available' buckets keep their own team.
create table if not exists public.rev_hist_team (
  caller_name_raw text not null, month date not null, team text not null, vertical text not null,
  primary key (caller_name_raw, month));
alter table public.rev_hist_team enable row level security;

alter table public.rev_daily add column if not exists hist_team text, add column if not exists hist_vertical text;
alter table public.rev_course_daily add column if not exists hist_team text, add column if not exists hist_vertical text;

create or replace function public._rev_hist_team(p_status text, p_team text, h_team text) returns text
  language sql immutable as $$ select case when p_status in ('current','resigned') then coalesce(h_team, 'Team not recorded') else p_team end $$;
create or replace function public._rev_hist_vertical(p_status text, p_vertical text, h_vertical text) returns text
  language sql immutable as $$ select case when p_status in ('current','resigned') then coalesce(h_vertical, 'Not recorded') else p_vertical end $$;

CREATE OR REPLACE FUNCTION public.rebuild_rev_daily_from(p_from date DEFAULT NULL::date)
 RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare n int;
begin
  if p_from is null then
    delete from rev_daily where true; delete from rev_course_daily where true;
  else
    delete from rev_daily where txn_date >= p_from; delete from rev_course_daily where txn_date >= p_from;
  end if;
  insert into rev_daily (txn_date, vertical, team, caller, caller_status, revenue, enrolments, payments,
                         calling_rev, collection_rev, other_rev, iit_rev, iit_enrol, iit_bal, iit_pay, hist_team, hist_vertical)
  select t.txn_date, t.vertical, t.team, t.caller, t.caller_status,
         sum(t.fee_paid), count(*) filter (where t.is_new_enrolment), sum(t.n_payments),
         coalesce(sum(t.fee_paid) filter (where t.rev_type = 'calling'), 0),
         coalesce(sum(t.fee_paid) filter (where t.rev_type = 'collection'), 0),
         coalesce(sum(t.fee_paid) filter (where t.rev_type = 'other'), 0),
         coalesce(sum(t.fee_paid) filter (where t.is_iit), 0),
         count(*) filter (where t.is_iit and t.is_new_enrolment),
         count(*) filter (where t.is_iit and t.rev_type = 'calling' and not t.is_new_enrolment and t.enrollment_type ~* 'balance'),
         coalesce(sum(t.n_payments) filter (where t.is_iit), 0),
         _rev_hist_team(t.caller_status, t.team, h.team), _rev_hist_vertical(t.caller_status, t.vertical, h.vertical)
  from revenue_txn t
  left join rev_hist_team h on h.caller_name_raw = t.caller_name_raw and h.month = date_trunc('month', t.txn_date)::date
  where p_from is null or t.txn_date >= p_from
  group by 1, 2, 3, 4, 5, 16, 17;
  get diagnostics n = row_count;
  insert into rev_course_daily (txn_date, vertical, team, caller, caller_status, course, rev_type, is_iit, revenue, enrolments, payments,
                                hist_team, hist_vertical)
  select t.txn_date, t.vertical, t.team, t.caller, t.caller_status, coalesce(nullif(t.course, ''), '(blank)'), t.rev_type, t.is_iit,
         sum(t.fee_paid), count(*) filter (where t.is_new_enrolment), sum(t.n_payments),
         _rev_hist_team(t.caller_status, t.team, h.team), _rev_hist_vertical(t.caller_status, t.vertical, h.vertical)
  from revenue_txn t
  left join rev_hist_team h on h.caller_name_raw = t.caller_name_raw and h.month = date_trunc('month', t.txn_date)::date
  where p_from is null or t.txn_date >= p_from
  group by 1, 2, 3, 4, 5, 6, 7, 8, 12, 13;
  return n;
end $function$;

drop function if exists public.rev_aggm_json(date, date, text, text, text[], text[], text, text[], boolean);
CREATE OR REPLACE FUNCTION public.rev_aggm_json(p_from date, p_to date, p_grain text DEFAULT 'none'::text, p_group text DEFAULT 'none'::text,
  p_verticals text[] DEFAULT NULL::text[], p_teams text[] DEFAULT NULL::text[], p_status text DEFAULT NULL::text,
  p_callers text[] DEFAULT NULL::text[], p_iit boolean DEFAULT false, p_hist boolean DEFAULT false)
 RETURNS json LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  with d as (   -- p_hist: the team at the time of the payment instead of today's
    select t.*, case when p_hist then t.hist_vertical else t.vertical end as v, case when p_hist then t.hist_team else t.team end as tm
    from rev_daily t where (select public.is_allowed()) and t.txn_date between p_from and p_to),
  base as (
    select public._rev_period(t.txn_date, p_grain) as period,
      case when p_group in ('vertical','team','caller') then t.v end as vertical,
      case when p_group in ('team','caller') then t.tm end as team,
      case when p_group = 'caller' then t.caller end as caller,
      case when p_group = 'caller' then t.caller_status end as caller_status,
      case when p_group = 'status' then t.caller_status end as status,
      sum(t.revenue) as revenue, sum(t.enrolments)::bigint as enrolments, sum(t.payments)::bigint as payments,
      sum(t.calling_rev) as calling_rev, sum(t.collection_rev) as collection_rev, sum(t.other_rev) as other_rev,
      sum(t.iit_rev) as iit_rev, sum(t.iit_enrol)::bigint as iit_enrol, sum(t.iit_bal)::bigint as iit_bal,
      sum(t.iit_pay)::bigint as iit_pay
    from d t
    where (coalesce(cardinality(p_verticals), 0) = 0 or t.v = any(p_verticals))
      and (coalesce(cardinality(p_teams), 0) = 0 or t.tm = any(p_teams))
      and (p_status is null or t.caller_status = p_status)
      and (coalesce(cardinality(p_callers), 0) = 0 or t.caller = any(p_callers))
      and (not p_iit or t.iit_pay > 0)
    group by 1, 2, 3, 4, 5, 6),
  x as (
    select t.*,
      case when p_hist then _rev_hist_vertical(t.caller_status, t.vertical, h.vertical) else t.vertical end as v,
      case when p_hist then _rev_hist_team(t.caller_status, t.team, h.team) else t.team end as tm
    from revenue_txn t
    left join rev_hist_team h on p_hist and h.caller_name_raw = t.caller_name_raw and h.month = date_trunc('month', t.txn_date)::date
    where (select public.is_allowed()) and t.is_iit and t.cust_key is not null and t.txn_date between p_from and p_to),
  sold as (   -- unique (customer, course) per caller in each period: each caller who took a payment counts a sale
    select public._rev_period(t.txn_date, p_grain) as period,
      case when p_group in ('vertical','team','caller') then t.v end as vertical,
      case when p_group in ('team','caller') then t.tm end as team,
      case when p_group = 'caller' then t.caller end as caller,
      case when p_group = 'caller' then t.caller_status end as caller_status,
      case when p_group = 'status' then t.caller_status end as status,
      count(distinct t.cust_key || '|' || t.course || '|' || coalesce(t.caller, ''))::bigint as iit_sold
    from x t
    where (coalesce(cardinality(p_verticals), 0) = 0 or t.v = any(p_verticals))
      and (coalesce(cardinality(p_teams), 0) = 0 or t.tm = any(p_teams))
      and (p_status is null or t.caller_status = p_status)
      and (coalesce(cardinality(p_callers), 0) = 0 or t.caller = any(p_callers))
    group by 1, 2, 3, 4, 5, 6)
  select coalesce(json_agg(r order by r.period nulls first, r.vertical nulls first, r.team nulls first, r.caller nulls first, r.caller_status nulls first), '[]'::json)
  from (select b.*, coalesce(s.iit_sold, 0) as iit_sold from base b left join sold s
          on s.period is not distinct from b.period and s.vertical is not distinct from b.vertical and s.team is not distinct from b.team
         and s.caller is not distinct from b.caller and s.caller_status is not distinct from b.caller_status and s.status is not distinct from b.status) r;
$function$;
grant execute on function public.rev_aggm_json(date, date, text, text, text[], text[], text, text[], boolean, boolean) to public, authenticated, service_role;

drop function if exists public.rev_coursesm(date, date, text, text[], text[], boolean, text);
CREATE OR REPLACE FUNCTION public.rev_coursesm(p_from date, p_to date, p_caller text DEFAULT NULL::text, p_verticals text[] DEFAULT NULL::text[],
  p_teams text[] DEFAULT NULL::text[], p_iit boolean DEFAULT false, p_rev_type text DEFAULT NULL::text, p_hist boolean DEFAULT false)
 RETURNS TABLE(course text, revenue numeric, enrolments bigint, payments bigint, sold bigint)
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  with c as (
    select course, sum(revenue) revenue, sum(enrolments)::bigint enrolments, sum(payments)::bigint payments
    from rev_course_daily
    where (select public.is_allowed()) and txn_date between p_from and p_to
      and (p_caller is null or caller = p_caller)
      and (coalesce(cardinality(p_verticals), 0) = 0 or (case when p_hist then hist_vertical else vertical end) = any(p_verticals))
      and (coalesce(cardinality(p_teams), 0) = 0 or (case when p_hist then hist_team else team end) = any(p_teams))
      and (not p_iit or is_iit)
      and (p_rev_type is null or rev_type = p_rev_type)
    group by 1 order by 2 desc limit 30),
  s as (
    select coalesce(nullif(t.course, ''), '(blank)') course, count(distinct t.cust_key || '|' || coalesce(t.caller, ''))::bigint sold
    from revenue_txn t
    left join rev_hist_team h on p_hist and h.caller_name_raw = t.caller_name_raw and h.month = date_trunc('month', t.txn_date)::date
    where p_iit and (select public.is_allowed()) and t.is_iit and t.cust_key is not null and t.txn_date between p_from and p_to
      and (p_caller is null or t.caller = p_caller)
      and (coalesce(cardinality(p_verticals), 0) = 0 or (case when p_hist then _rev_hist_vertical(t.caller_status, t.vertical, h.vertical) else t.vertical end) = any(p_verticals))
      and (coalesce(cardinality(p_teams), 0) = 0 or (case when p_hist then _rev_hist_team(t.caller_status, t.team, h.team) else t.team end) = any(p_teams))
      and (p_rev_type is null or t.rev_type = p_rev_type)
    group by 1)
  select c.course, c.revenue, c.enrolments, c.payments, case when p_iit then coalesce(s.sold, 0) end
  from c left join s using (course) order by c.revenue desc;
$function$;
grant execute on function public.rev_coursesm(date, date, text, text[], text[], boolean, text, boolean) to public, authenticated, service_role;

drop function if exists public.rev_dims_json();
CREATE OR REPLACE FUNCTION public.rev_dims_json(p_hist boolean DEFAULT false)
 RETURNS json LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  select coalesce(json_agg(r), '[]'::json) from (
    select case when p_hist then hist_vertical else vertical end as vertical, case when p_hist then hist_team else team end as team,
           caller, caller_status, min(txn_date) as first_date, max(txn_date) as last_date
    from rev_daily where (select public.is_allowed())
    group by 1, 2, 3, 4 order by 1, 2, 3) r;
$function$;
revoke all on function public.rev_dims_json(boolean) from public;
grant execute on function public.rev_dims_json(boolean) to authenticated, service_role;
