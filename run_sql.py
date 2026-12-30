"""Run named queries from a SQL file, in order.

Usage: python run_sql.py sql/01_profile.sql [query_name ...]

Tables built along the way are kept in taxi.duckdb (not committed), which can be
deleted and rebuilt from the raw files at any time.
"""
import os
import re
import sys
from pathlib import Path

import duckdb

ROOT = Path(__file__).resolve().parent


def connect():
    con = duckdb.connect(str(ROOT / "taxi.duckdb"))
    trips = (ROOT / "yellow_tripdata_2026-10.parquet").as_posix()
    zones = (ROOT / "taxi_zone_lookup.csv").as_posix()
    con.execute(f"CREATE OR REPLACE VIEW trips AS SELECT * FROM read_parquet('{trips}')")
    con.execute(f"CREATE OR REPLACE VIEW zones AS SELECT * FROM read_csv('{zones}', header = true)")
    return con


def load_queries(path):
    parts = re.split(r"^-- name: (\w+)\s*$", Path(path).read_text(encoding="utf-8"), flags=re.M)
    return dict(zip(parts[1::2], parts[2::2]))


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    queries = load_queries(sys.argv[1])
    os.chdir(ROOT)
    (ROOT / "output").mkdir(exist_ok=True)
    con = connect()
    for name in sys.argv[2:] or queries:
        print(f"\n== {name}")
        body = re.sub(r"^\s*--.*$", "", queries[name], flags=re.M).strip()
        if re.match(r"(CREATE|COPY)\b", body, flags=re.I):
            con.execute(body)
            print("done")
        else:
            con.sql(body).show(max_rows=200, max_width=250)
