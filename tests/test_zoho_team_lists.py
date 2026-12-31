"""Teamlist and MonthwiseTeamList from the Zoho files (Amit, 31 Dec 2026)."""
import csv
import gzip
import io

from etl import config as C
from etl.refresh import build_monthwise, build_roster, rows_differ
from etl.sheets import read_file


def packed(rows):
    f = io.StringIO()
    csv.writer(f).writerows(rows)
    return gzip.compress(f.getvalue().encode())


def test_the_zoho_files_give_the_same_lists():
    team = read_file(packed([["Email id", "Designation", "Caller Name", "Team Name", "Vertical", "Analyst", "Sales Leader", "Mcube DID"],
                             ["asha@x", "AC", "Asha", "Elite", "Team Uzair", "An", "L", "1"]]), C.ROSTER_COLUMNS, ("email", "name", "vertical"))
    assert team[0]["name"] == "Asha" and len(build_roster(team)[2]) == 1
    head = ["Email id", "Academic Counselor/TL/ATL", "Caller Name", "Team Name", "Vertical", "Analyst", "Status", "Target", "Month"]
    zoho = read_file(packed([head, ["asha@x", "AC", "Asha", "Elite", "Team Uzair", "An", "Active", "5", "01/12/2026"]]), C.MONTHWISE_COLUMNS, ("name", "vertical", "month"))
    google = [{**zoho[0], "month": "2026-12-01", "name": "ASHA ", "_row": 9}]
    assert [str(m) for m in build_monthwise(zoho)["email"]["asha@x"]] == ["2026-12-01"]
    assert rows_differ(google, zoho) == 0
    assert rows_differ(google, [{**zoho[0], "team": "ID"}]) == 2
