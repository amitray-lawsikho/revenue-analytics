"""Google is closed (Amit, 17 Dec 2026 and 1 Jan 2027): the refresh reads nothing from it."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def test_nothing_reads_google():
    code = "".join(p.read_text() for p in (ROOT / "etl").glob("*.py")) + (ROOT / "requirements.txt").read_text() \
        + (ROOT / ".github/workflows/refresh.yml").read_text()
    for word in ("googleapis", "google.cloud", "google.oauth2", "google-", "BQ_CREDENTIALS", "SHEET_ID"):
        assert word not in code, word


def test_an_empty_closed_year_stops_the_run():
    import inspect
    from etl import refresh
    code = inspect.getsource(refresh.main)
    assert "C.year_file(tab)" in code and 'raise RuntimeError(f"No payments in the file of {tab}")' in code
