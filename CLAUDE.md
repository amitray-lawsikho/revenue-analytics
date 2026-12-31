# Revenue Analytics Dashboard

Revenue Metrics (overall, vertical, team, caller) for all LawSikho / Skill Arbitrage payments; calling is collected but hidden for now;
by day, week, month and financial year, compared with the same dates last year. Rules: [docs/definitions.md](docs/definitions.md) (never change without Amit's OK).

## How it runs
- `etl/refresh.py`: Google Sheets (Teamlist, MonthwiseTeamList = a resigned caller's latest team (one team per caller for all history; Amit, 28 Nov 2026), Combined, Consolidated FY tabs, Bootcamp Joining monthly tabs as daily totals: every "<Month> <Year>" tab of "Bootcamp Joining 2026 - Revised", Amit 18 Dec 2026) -> Supabase (BigQuery calling tables no longer read: dropped 17 Dec 2026 for the move off Google; calls_daily keeps its old rows)
  project "Counsellor Performance" (`oifzauaspvfkmzyutwtj`).
- Repo `amitray-lawsikho/revenue-analytics` (renamed from counsellor-performance on 26 Oct 2026; `_dispatch_refresh` uses the new name).
- `.github/workflows/refresh.yml`: workflow_dispatch only; Supabase pg_cron / the Update button start it.
  No Claude and no LLM call in daily runs.
- `web/`: static dashboard "Revenue Analytics Dashboard" (no build step) at https://counsellor-performance.amitray.workers.dev (Cloudflare, deploys on push to main); no sign-in page of its own: opened only through the Sales Intelligence Portal (Amit, 18 Nov 2026), whose `portal-open` edge function here writes a 12-hour `portal_grant` (`is_allowed`, `can_see_students`) and returns a one-time sign-in link. The portal's Data sync page (portal admins, 25 Nov 2026) reads the last update and starts Update data through the edge function `portal-sync` (same portal sign-in check; `portal_refresh_status` / `portal_request_refresh`, service role only).
- Database objects: tables roster, name_alias, revenue_txn, rev_daily (dashboard summary, rebuilt each run; `hist_team` / `hist_vertical` = team at the time from `rev_hist_team`, for "Show older teams", Amit 26 Dec 2026, migration `20261226_show_older_teams.sql`; revenue types: Bootcamp - Direct = Collection, Direct = its own type, `_rev_shown_type`, Amit 31 Dec 2026, migration `20261231_direct_revenue_type.sql`), calls_daily, unmapped_names, refresh_log, allowed_users;
  functions rev_aggm_json / rev_dims_json / rev_coursesm (revenue + IIT pages), request_refresh (Update button; Revenue admins only via `rev_can_update`, Amit 25 Nov 2026), _dispatch_refresh + pg_cron jobs
  (09:00 full and 11:35 IST; 17:00 and 23:00 dropped 22 Dec 2026 to stay inside the GitHub free minutes, Amit) using the Vault secret github_token; get_perf/get_courses (calling, unused). Change schema with a migration, keep RLS on.

- Combined from Zoho (Amit, 31 Dec 2026: nothing is typed on Google from 1 Jan 2027): after `COMBINED_GOOGLE_UNTIL` the refresh reads the private Storage file
  `sheets/combined.csv.gz`, left by the job `mirror revenue` of daily_sales_scheduled_automation (08:45, 11:20 IST and later), instead of the Google sheet. Until then `zoho_check` in
  refresh_log compares both. After the same day Teamlist and MonthwiseTeamList come from `sheets/teamlist.csv.gz` / `sheets/monthwise.csv.gz` (job `team` of that repo: the Zoho Sales Team Reports; until then
  `Teamlist_zoho_check` / `MonthwiseTeamList_zoho_check` in refresh_log count the differing rows). The Consolidated FY tabs and Bootcamp Joining are still read from Google.

- "Update Sales Team Reports" above Update data (Amit, 31 Dec 2026): starts the job that fills this month's and last month's Zoho Sales Team Reports from the payments portal
  (repo daily_sales_scheduled_automation, `portal/`); it does not change this dashboard's figures. Only people ticked in the portal see it (`portal.access.opts.sales`); edge function
  `sales-update` in the Calling project checks the sign-in and the tick. Its source is in that repo.

## Rules
- Student Dictionary (Amit, 17 Nov 2026): student name, phone (last 10 digits), email, Total fees paid (for Ops) and Course Price of New enrollment
  and balance rows are stored only in private tables `rev_student_txn` / `rev_student` / `rev_student_course` (RLS on, no policies), rebuilt by
  `rebuild_students()` after each run (the refresh calls `request_students_rebuild`; pg_cron `rev-students-rebuild` runs it in the database, result in `rev_bg_job`) and read only via `rev_students_json` / `rev_student_json` by people given Student Dictionary in the portal (`portal_grant.students`); its Export button (Amit, 20 Nov 2026) downloads the current flag tab, dates, filters and search as CSV in the browser. Never log, print or dump them.
- Outside the Student Dictionary, phone and email are read only to make keyed one-way codes (`revenue_txn.cust_key` for IIT rows; `ph_key`/`em_key` for New enrollment ≥ ₹999, used by the Leads Console Realtime Tracker through `lc_rev_match`; Amit, 30 Oct 2026) and are never stored, logged or printed (the column list in `etl/config.py`; Amit, 30 Oct 2026).
- Free plan, 500 MB (Amit, 26 Nov 2026: it reached 519 MB because every refresh rewrote every row): `revenue_txn` / `rev_student_txn`
  are written without `load_id` (it defaults to the first load) and trigger `zz_skip_same` (suppress_redundant_updates_trigger) skips
  an update that changes nothing; rows gone from the reloaded sheets are deleted by id with `rev_prune` (16 id prefixes). Never bring
  back "delete where load_id <> this run". If the database nears 450 MB, `vacuum (full)` the big tables at a quiet time.
- Keys only in env / GitHub secrets: BQ_CREDENTIALS, SUPABASE_URL, SUPABASE_SERVICE_KEY. Never print them. The customer-code key lives only in Supabase (`_rev_secret`, read via `_rev_hash_key`, service role).
- Token economy: inspect headers + a few rows, aggregate in SQL; never dump whole sheets or tables into chat.
- Run `python -m pytest -q` before every push; add a test with each rule change.
