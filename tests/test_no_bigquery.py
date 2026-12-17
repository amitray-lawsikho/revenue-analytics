"""Google is being closed (Amit, 17 Dec 2026): the refresh must not read BigQuery any more."""
from pathlib import Path

from etl import refresh


def test_no_bigquery_scope():
    assert not any("bigquery" in s for s in refresh.SCOPES)


def test_refresh_does_not_read_calls_from_bigquery():
    src = Path(refresh.__file__).read_text()
    assert "from google.cloud import bigquery" not in src
    assert "fetch_daily(" not in src
