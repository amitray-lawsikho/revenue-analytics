"""'Show older teams' (Amit, 26 Dec 2026): a toggle left of 'Show older names', off by default, sent as p_hist."""
from pathlib import Path

WEB = Path(__file__).resolve().parents[1] / "web"
MIG = Path(__file__).resolve().parents[1] / "supabase" / "migrations" / "20261226_show_older_teams.sql"


def test_toggle_left_of_older_names_and_off_by_default():
    html = (WEB / "index.html").read_text()
    a, b = html.index('id="f-oldteams"'), html.index('id="f-older"')
    assert a < b
    tag = html[html.rfind("<input", 0, a):html.index(">", a)]
    assert "checked" not in tag


def test_every_query_carries_the_choice():
    js = (WEB / "app.js").read_text()
    assert js.count("p_hist: oldTeams()") == 2            # revenue summary + courses
    assert '"rev_dims_json", oldTeams()' in js             # pickers list the team names of the time


def test_migration_keeps_today_view_and_marks_missing_months():
    sql = MIG.read_text()
    assert "'Team not recorded'" in sql and "p_hist boolean DEFAULT false" in sql
    assert "revenue_txn set" not in sql.replace(" ", " ")   # revenue_txn is never rewritten (free plan)
