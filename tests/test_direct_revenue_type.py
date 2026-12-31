"""Bootcamp - Direct counts as Collection and Direct payments are a type of their own (Amit, 31 Dec 2026)."""
from pathlib import Path

from etl.rules import revenue_type, shown_type

ROOT = Path(__file__).resolve().parents[1]


def shown(enrollment, status, caller):
    return shown_type(revenue_type(enrollment), status, caller)


def test_shown_type():
    for name in ("Bootcamp - Direct", "Bootcamp - Direct-International"):
        assert shown("New enrollment", "direct", name) == "collection"
    assert shown("New enrollment", "direct", "Direct") == "direct"
    assert shown("New enrollment - balance payment", "direct", "Direct") == "direct"
    assert shown("Other revenue", "direct", "Direct") == "direct"
    assert shown("", "direct", "Bootcamp Joining - Direct") == "direct"
    assert shown("Bootcamp collections - balance payments", "direct", "Direct") == "collection"
    # callers and blank callers keep the Enrollment-based type
    assert shown("New enrollment", "current", "Asha Rao") == "calling"
    assert shown("New enrollment", "no caller", "Lead details not available") == "calling"
    assert shown("Other revenue", "resigned", "Old Person") == "other"


def test_summaries_use_the_shown_type_and_payments_are_not_rewritten():
    sql = (ROOT / "supabase/migrations/20261231_direct_revenue_type.sql").read_text()
    for t in ("calling", "collection", "direct", "other"):
        assert f"_rev_shown_type(t.rev_type, t.caller_status, t.caller) = '{t}'" in sql
    assert "update revenue_txn" not in sql.lower()


def test_dashboard_has_the_direct_type():
    js, html = (ROOT / "web/app.js").read_text(), (ROOT / "web/index.html").read_text()
    assert 'kpi("Direct payments"' in js and "calling_enrol" in js
    assert '<option value="direct" title=' in html
