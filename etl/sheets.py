"""Read the wanted columns of a sheet kept as a private gzipped CSV file."""
from __future__ import annotations

from typing import Iterable

from etl.rules import norm_header

def find_columns(header: list[str], wanted: dict[str, tuple[str, ...]], required: Iterable[str]) -> dict[str, int]:
    """Map each wanted field to its column index. Exact header match first, then prefix match."""
    h = [norm_header(x) for x in header]
    out: dict[str, int] = {}
    for field, names in wanted.items():
        idx = next((i for i, x in enumerate(h) if x in names), None)
        if idx is None:
            idx = next((i for i, x in enumerate(h) if any(x.startswith(n) for n in names)), None)
        if idx is not None:
            out[field] = idx
    missing = [f for f in required if f not in out]
    if missing:
        raise RuntimeError(f"Columns not found: {missing}. Header was: {header}")
    return out


def read_file(data: bytes, wanted: dict[str, tuple[str, ...]], required: Iterable[str]) -> list[dict]:
    """Rows as dicts with only the wanted fields, plus '_row' (row number in the sheet)."""
    import csv
    import gzip
    import io
    table = csv.reader(io.StringIO(gzip.decompress(data).decode("utf-8")))
    cols = find_columns(next(table, []), wanted, required)
    rows = []
    for n, line in enumerate(table, 2):
        row = {f: (line[i] if i < len(line) else "") for f, i in cols.items()}
        if any(v.strip() for v in row.values()):
            rows.append({**row, "_row": n})
    return rows


def write_file(rows: list[dict], wanted: dict[str, tuple[str, ...]]) -> bytes:
    """Rows as a gzipped CSV that read_file gives back the same, row numbers included."""
    import csv
    import gzip
    import io
    cols = [f for f in wanted if any(f in r for r in rows)]
    f = io.StringIO()
    out, at = csv.writer(f), 2
    out.writerow([wanted[c][0] for c in cols])
    for r in rows:
        for _ in range(r["_row"] - at):
            out.writerow([""] * max(2, len(cols)))
        out.writerow([r.get(c, "") for c in cols]); at = r["_row"] + 1
    return gzip.compress(f.getvalue().encode("utf-8"))
