"""Question 2: which empty cars should move where, for the fewest miles?

Question 1 gave every zone a number for each hour: drop-offs minus pickups.
  Above zero: the zone has spare cars.
  Below zero: the zone needs cars.

For each hour, this script matches spare cars to the zones that need them.
It covers as much of the need as it can, using the fewest miles.
"""
import duckdb
import numpy as np
import pandas as pd
from scipy.optimize import linprog
from scipy.sparse.csgraph import shortest_path

MIN_TRIPS = 10   # only trust a distance if at least 10 trips were recorded
BONUS = 1000     # reward for each car moved, so covering need always comes first


def get_distances(con):
    """Return a table of miles from every zone to every other zone."""
    pairs = con.execute(f"SELECT from_zone, to_zone, miles FROM pair_miles WHERE trips >= {MIN_TRIPS}").df()
    table = pairs.pivot(index="from_zone", columns="to_zone", values="miles")
    # Some pairs have too few trips. For those, go through the zones in between:
    # if we know A to B and B to C, we can work out A to C.
    miles = shortest_path(table.fillna(0).to_numpy())
    return pd.DataFrame(miles, index=table.index, columns=table.columns)


def match_cars(spare, needed, miles):
    """Decide how many cars go from each spare zone to each zone in need."""
    n_from, n_to = len(spare), len(needed)
    # There is one unknown for each from-to pair: how many cars make that move.
    # Each move costs its miles, minus a big bonus for covering a needed car.
    cost = miles.flatten() - BONUS

    limits = []
    for i in range(n_from):              # a zone can't send more cars than it has
        row = np.zeros((n_from, n_to))
        row[i, :] = 1
        limits.append(row.flatten())
    for j in range(n_to):                # a zone can't receive more than it needs
        row = np.zeros((n_from, n_to))
        row[:, j] = 1
        limits.append(row.flatten())

    # linprog finds the cheapest answer that stays within the limits.
    result = linprog(cost, A_ub=np.array(limits), b_ub=np.concatenate([spare, needed]))
    if not result.success:
        raise RuntimeError(result.message)
    return result.x.reshape(n_from, n_to)


def main():
    con = duckdb.connect("taxi.duckdb")
    distances = get_distances(con)
    zone_hour = con.execute("SELECT zone_id, hr, net_weekday, net_weekend FROM zone_hour ORDER BY zone_id, hr").df()
    zone_hour = zone_hour[zone_hour.zone_id.isin(distances.index)]

    moves = []
    for day_type in ["weekday", "weekend"]:
        for hour in range(24):
            net = zone_hour[zone_hour.hr == hour].set_index("zone_id")[f"net_{day_type}"]
            spare = net[net > 0]
            needed = -net[net < 0]
            miles = distances.loc[spare.index, needed.index].to_numpy()
            cars = match_cars(spare.to_numpy(), needed.to_numpy(), miles)
            for i, from_zone in enumerate(spare.index):
                for j, to_zone in enumerate(needed.index):
                    if cars[i, j] >= 0.01:
                        moves.append([day_type, hour, from_zone, to_zone, cars[i, j], miles[i, j]])

    results = pd.DataFrame(moves, columns=["day_type", "hour", "from_zone", "to_zone", "cars", "miles_each"])
    con.register("results", results)
    con.execute("CREATE OR REPLACE TABLE moves AS SELECT * FROM results")
    print(f"Saved {len(results):,} moves")


if __name__ == "__main__":
    main()
