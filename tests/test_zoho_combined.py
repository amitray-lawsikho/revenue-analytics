"""Combined comes from Zoho after 31 Dec 2026 (Amit): the same rows, whichever side they are read from."""
import csv
import gzip
import io
from datetime import date

import pytest

from etl import config as C
from etl.sheets import read_file

NEED = ("date", "fee_paid", "caller", "enrollment")


def packed(rows):
    f = io.StringIO()
    csv.writer(f).writerows(rows)
    return gzip.compress(f.getvalue().encode())


def test_rows_keep_their_sheet_row_number():
    head = ["LawSikho/Skill Arbitrage", "Date", "Name ", "Contact No", "Course", "Fee paid", "Caller name         (for ops) for x", "Enrollment", "Team"]
    rows = read_file(packed([head, ["LawSikho", "2027-01-01", "A, B", "9800000001", "C", "1000", "Asha", "New enrollment", "Elite"], [""] * 9,
                             ["LawSikho", "2027-01-02", "D", "9800000002", "C", "5", "Ben", "x", "ID"]]), C.REVENUE_COLUMNS, NEED)
    assert [r["_row"] for r in rows] == [2, 4]
    assert (rows[0]["date"], rows[0]["cust_name"], rows[0]["caller"], rows[0]["team"]) == ("2027-01-01", "A, B", "Asha", "Elite")


def test_a_file_without_the_needed_columns_stops_the_run():
    with pytest.raises(RuntimeError):
        read_file(packed([["Date", "Name"], ["x", "y"]]), C.REVENUE_COLUMNS, NEED)


def test_google_is_read_up_to_the_last_day_of_2026():
    assert C.COMBINED_GOOGLE_UNTIL == date(2026, 12, 31)
