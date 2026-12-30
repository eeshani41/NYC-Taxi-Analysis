"""Question 2: which empty cars should move where, each hour, for the fewest miles?

For each day type (weekday, weekend) this solves a linear program over an
average day. Every zone-hour starts with its net from question 1:
  net > 0: spare cars     net < 0: cars needed
The solver covers as many needed cars as possible, then minimises empty miles.

Two versions:
  no_wait  spare cars are used in the hour they appear, or not at all
  wait     spare cars may also park and be used later (the day repeats)

Writes table `moves` to taxi.duckdb and CSVs to output/.
"""
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import duckdb
import numpy as np
import pandas as pd
from scipy.optimize import linprog
from scipy.sparse import coo_matrix, csr_matrix
from scipy.sparse.csgraph import shortest_path

ROOT = Path(__file__).resolve().parent
MIN_TRIPS = 10        # recorded trips needed before a pair's median is trusted
THIN_MIN_TRIPS = 3    # lower bar, only for zones with fewer than 3 trusted links
UNMET = 1000.0        # miles-equivalent penalty: coverage always comes first
PARK = 0.001          # tiny cost of parking, higher in zones that run short, so
PARK_SHORT = 0.002    # cars wait where they are spare and leave when needed


def build_distances(con):
    """Direct medians where well supported, joined up through in-between zones."""
    pairs = con.sql("SELECT * FROM pair_miles").df()
    ids = np.array([r[0] for r in con.sql(
        "SELECT LocationID FROM zones WHERE LocationID NOT IN (264, 265) ORDER BY 1").fetchall()])
    pos = {z: k for k, z in enumerate(ids)}
    pairs["i"], pairs["j"] = pairs.from_zone.map(pos), pairs.to_zone.map(pos)
    n = len(ids)
    good = pairs.trips >= MIN_TRIPS
    outs = np.bincount(pairs.i[good], minlength=n)
    ins = np.bincount(pairs.j[good], minlength=n)
    thin = (outs[pairs.i] < 3) | (ins[pairs.j] < 3)
    use = pairs[good | (thin & (pairs.trips >= THIN_MIN_TRIPS))]
    direct = np.full((n, n), np.inf)
    direct[use.i, use.j] = use.miles
    # A zone with trips in only one direction borrows the reverse distance.
    for k in range(n):
        if np.isinf(direct[k]).all():
            direct[k] = direct[:, k]
        if np.isinf(direct[:, k]).all():
            direct[:, k] = direct[k]
    graph = csr_matrix(np.where(np.isinf(direct), 0, direct))
    return ids, pairs, direct, shortest_path(graph, method="D")


def essential_links(dist):
    """Links not already explained by going through another zone."""
    n = len(dist)
    links = []
    for i in range(n):
        via = np.full(n, np.inf)
        for k in range(n):
            if k != i and np.isfinite(dist[i, k]):
                row = dist[i, k] + dist[k]
                row[k] = np.inf
                via = np.minimum(via, row)
        for j in np.flatnonzero(np.isfinite(dist[i]) & (dist[i] < via - 1e-9)):
            if j != i:
                links.append((i, j))
    return np.array(links)


def solve_day(net, dist, links, wait):
    """net: zones x 24. Returns net cars leaving (+) or arriving (-), unmet, parked."""
    n, H = net.shape
    E = len(links)
    node = np.arange(n * H).reshape(n, H)
    rows, cols, vals, cost, upper = [], [], [], [], []
    nvar = 0

    def add(r_out, r_in, c, ub=None):
        nonlocal nvar
        m = len(c)
        idx = np.arange(nvar, nvar + m)
        for r, v in ((r_out, 1.0), (r_in, -1.0)):
            if r is not None:
                rows.append(r); cols.append(idx); vals.append(np.full(m, v))
        cost.append(c)
        upper.append(np.full(m, np.inf) if ub is None else ub)
        nvar += m
        return idx

    lengths = dist[links[:, 0], links[:, 1]]
    move = add(node[links[:, 0]].ravel(), node[links[:, 1]].ravel(), np.repeat(lengths, H))
    unmet = add(None, node.ravel(), np.full(n * H, UNMET), np.maximum(-net, 0).ravel())
    add(node.ravel(), None, np.zeros(n * H))                       # spare, never needed
    park = add(node.ravel(), np.roll(node, -1, axis=1).ravel(), np.repeat(np.where(net.sum(axis=1) < 0, PARK_SHORT, PARK), H)) if wait else None
    A = coo_matrix((np.concatenate(vals), (np.concatenate(rows), np.concatenate(cols))), shape=(n * H, nvar))
    res = linprog(np.concatenate(cost), A_eq=A.tocsr(), b_eq=net.ravel(),
                  bounds=np.column_stack([np.zeros(nvar), np.concatenate(upper)]), method="highs")
    if res.status != 0:
        raise RuntimeError(res.message)
    f = res.x[move].reshape(E, H)
    out = np.zeros((n, H))
    np.add.at(out, links[:, 0], f)
    np.add.at(out, links[:, 1], -f)
    parked = res.x[park].reshape(n, H) if wait else np.zeros((n, H))
    return out, res.x[unmet].reshape(n, H), parked, float((f.sum(axis=1) * lengths).sum())


def match_hour(out, dist):
    """Turn one hour's departures and arrivals into from-to moves, fewest miles."""
    s, d = np.flatnonzero(out > 1e-7), np.flatnonzero(out < -1e-7)
    if not len(s):
        return []
    supply, demand = out[s], -out[d]
    demand = demand * supply.sum() / demand.sum()
    a, b = len(s), len(d)
    var = np.arange(a * b)
    A = coo_matrix((np.ones(2 * a * b), (np.concatenate([var // b, a + var % b]), np.tile(var, 2))))
    res = linprog(dist[np.ix_(s, d)].ravel(), A_eq=A.tocsr(), b_eq=np.concatenate([supply, demand]), method="highs")
    if res.status != 0:
        raise RuntimeError(res.message)
    x = res.x.reshape(a, b)
    return [(s[i], d[j], x[i, j], dist[s[i], d[j]]) for i, j in zip(*np.nonzero(x > 1e-6))]


def solve_version(day, version, net, dist, links, ids):
    """Solve one day type and version; return moves, hourly summary and a report line."""
    out, unmet, parked, miles = solve_day(net, dist, links, version == "wait")
    moves, hourly, naive = [], [], 0.0
    for h in range(24):
        found = match_hour(out[:, h], dist)
        moves += [(day, version, h, ids[i], ids[j], c, m) for i, j, c, m in found]
        s, d = np.maximum(out[:, h], 0), np.maximum(-out[:, h], 0)
        a, b = np.flatnonzero(s > 1e-7), np.flatnonzero(d > 1e-7)
        if len(a):  # same departures and arrivals, matched without regard to distance
            naive += (np.outer(s[a], d[b]) / d[b].sum() * dist[np.ix_(a, b)]).sum()
        hourly.append((day, version, h, np.maximum(-net[:, h], 0).sum(), np.maximum(net[:, h], 0).sum(),
                       unmet[:, h].sum(), sum(c for _, _, c, _ in found), parked[:, h].sum(),
                       sum(c * m for _, _, c, m in found)))
    cars, got = sum(x[5] for x in moves), sum(x[5] * x[6] for x in moves)
    assert abs(got - miles) < 0.01 * miles, (got, miles)
    # Every zone-hour must balance: net - left + parked before - parked after + unmet >= 0.
    slack = net - out + unmet - parked + (np.roll(parked, 1, axis=1) if version == "wait" else 0)
    assert slack.min() > -1e-5, slack.min()
    need, spare = np.maximum(-net, 0).sum(), np.maximum(net, 0).sum()
    line = (f"{day:8}{version:8} needed {need:6.0f} spare {spare:6.0f} moved {cars:6.0f} unmet {unmet.sum():5.0f} "
            f"({100 * (1 - unmet.sum() / need):.1f}% covered) miles {miles:7.0f} per move {miles / cars:.2f} "
            f"ignoring distance {naive:7.0f} most parked {parked.sum(axis=0).max():.0f}")
    return moves, hourly, line


def main():
    con = duckdb.connect(str(ROOT / "taxi.duckdb"))
    ids, pairs, direct, dist = build_distances(con)
    links = essential_links(dist)
    print(f"zones {len(ids)}, trusted direct pairs {np.isfinite(direct).sum()}, essential links {len(links)}")

    # Check joined-up distances against direct medians.
    ok = pairs[pairs.trips >= MIN_TRIPS]
    r = dist[ok.i, ok.j] / ok.miles
    print("shortest route / direct median, trusted pairs:", r.quantile([.05, .25, .5]).round(3).tolist(),
          "trip-weighted mean", round(np.average(r, weights=ok.trips), 3))
    held = pairs[(pairs.trips >= 5) & (pairs.trips < MIN_TRIPS) & np.isinf(direct[pairs.i, pairs.j])]
    r = dist[held.i, held.j] / held.miles
    print(f"filled gaps / recorded median, {len(held)} pairs with 5-9 trips:", r.quantile([.1, .25, .5, .75, .9]).round(3).tolist())

    zh = con.sql("SELECT zone_id, hr, net_weekday, net_weekend FROM zone_hour").df()
    all_moves, hourly, jobs = [], [], []
    cut_off = np.isinf(dist).sum(axis=1) > len(ids) / 2
    with ProcessPoolExecutor(max_workers=4) as pool:
        for day in ("weekday", "weekend"):
            net = zh.pivot(index="zone_id", columns="hr", values=f"net_{day}").loc[ids].to_numpy(float, copy=True)
            lost = cut_off & (np.abs(net).sum(axis=1) > 0)
            if lost.any():
                print(day, "left out, no usable distances:", ids[lost].tolist(), "events/day", round(np.abs(net[lost]).sum(), 2))
                net[lost] = 0
            jobs += [pool.submit(solve_version, day, v, net, dist, links, ids) for v in ("no_wait", "wait")]
        for job in jobs:
            m, h, line = job.result()
            all_moves += m
            hourly += h
            print(line)
    moves = pd.DataFrame(all_moves, columns=["day_type", "version", "hour", "from_zone", "to_zone", "cars", "miles_each"])
    hours = pd.DataFrame(hourly, columns=["day_type", "version", "hour", "needed", "spare", "unmet", "arriving", "parked", "empty_miles"])
    con.register("solved_moves", moves)
    con.register("solved_hours", hours)
    con.execute("CREATE OR REPLACE TABLE moves AS SELECT * FROM solved_moves")
    con.execute("CREATE OR REPLACE TABLE move_hours AS SELECT * FROM solved_hours")
    saved = con.execute("SELECT sum(cars * miles_each) FROM moves").fetchone()[0]
    assert abs(saved - hours.empty_miles.sum()) < 1, "saved moves differ from the solution"
    (ROOT / "output").mkdir(exist_ok=True)
    con.execute(f"""COPY (SELECT day_type, version, hour, f.Zone AS from_zone, t.Zone AS to_zone, from_zone AS from_id, to_zone AS to_id,
                          round(cars, 2) AS cars, round(miles_each, 2) AS miles_each
                          FROM moves m JOIN zones f ON f.LocationID = m.from_zone JOIN zones t ON t.LocationID = m.to_zone
                          WHERE cars >= 0.01 ORDER BY ALL) TO '{(ROOT / 'output/q2_moves.csv').as_posix()}' (HEADER)""")


if __name__ == "__main__":
    main()
