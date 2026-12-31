-- Revenue types (Amit, 31 Dec 2026): "Bootcamp - Direct" counts as Collection, and Direct payments are a type of their own.
-- revenue_txn.rev_type stays the Enrollment-based type and is not rewritten (free plan, 500 MB); the summaries use _rev_shown_type.
-- Python twin: etl/rules.py shown_type.
create or replace function public._rev_shown_type(p_type text, p_status text, p_caller text) returns text
  language sql immutable as $$ select case
    when p_status is distinct from 'direct' then p_type
    when p_type = 'collection' then 'collection'
    when p_caller ~* 'bootcamp' and p_caller !~* 'bootcamp joining' then 'collection'
    else 'direct' end $$;

alter table public.rev_daily add column if not exists direct_rev numeric not null default 0,
  add column if not exists calling_enrol integer not null default 0;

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
                         calling_rev, collection_rev, other_rev, iit_rev, iit_enrol, iit_bal, iit_pay, hist_team, hist_vertical, direct_rev, calling_enrol)
  select t.txn_date, t.vertical, t.team, t.caller, t.caller_status,
         sum(t.fee_paid), count(*) filter (where t.is_new_enrolment), sum(t.n_payments),
         coalesce(sum(t.fee_paid) filter (where _rev_shown_type(t.rev_type, t.caller_status, t.caller) = 'calling'), 0),
         coalesce(sum(t.fee_paid) filter (where _rev_shown_type(t.rev_type, t.caller_status, t.caller) = 'collection'), 0),
         coalesce(sum(t.fee_paid) filter (where _rev_shown_type(t.rev_type, t.caller_status, t.caller) = 'other'), 0),
         coalesce(sum(t.fee_paid) filter (where t.is_iit), 0),
         count(*) filter (where t.is_iit and t.is_new_enrolment),
         count(*) filter (where t.is_iit and t.rev_type = 'calling' and not t.is_new_enrolment and t.enrollment_type ~* 'balance'),
         coalesce(sum(t.n_payments) filter (where t.is_iit), 0),
         _rev_hist_team(t.caller_status, t.team, h.team), _rev_hist_vertical(t.caller_status, t.vertical, h.vertical),
         coalesce(sum(t.fee_paid) filter (where _rev_shown_type(t.rev_type, t.caller_status, t.caller) = 'direct'), 0),
         count(*) filter (where t.is_new_enrolment and _rev_shown_type(t.rev_type, t.caller_status, t.caller) = 'calling')
  from revenue_txn t
  left join rev_hist_team h on h.caller_name_raw = t.caller_name_raw and h.month = date_trunc('month', t.txn_date)::date
  where p_from is null or t.txn_date >= p_from
  group by 1, 2, 3, 4, 5, 16, 17;
  get diagnostics n = row_count;
  insert into rev_course_daily (txn_date, vertical, team, caller, caller_status, course, rev_type, is_iit, revenue, enrolments, payments,
                                hist_team, hist_vertical)
  select t.txn_date, t.vertical, t.team, t.caller, t.caller_status, coalesce(nullif(t.course, ''), '(blank)'), _rev_shown_type(t.rev_type, t.caller_status, t.caller), t.is_iit,
         sum(t.fee_paid), count(*) filter (where t.is_new_enrolment), sum(t.n_payments),
         _rev_hist_team(t.caller_status, t.team, h.team), _rev_hist_vertical(t.caller_status, t.vertical, h.vertical)
  from revenue_txn t
  left join rev_hist_team h on h.caller_name_raw = t.caller_name_raw and h.month = date_trunc('month', t.txn_date)::date
  where p_from is null or t.txn_date >= p_from
  group by 1, 2, 3, 4, 5, 6, 7, 8, 12, 13;
  return n;
end $function$;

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
      sum(t.direct_rev) as direct_rev, sum(t.calling_enrol)::bigint as calling_enrol,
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

select public.rebuild_rev_daily_from(null);
