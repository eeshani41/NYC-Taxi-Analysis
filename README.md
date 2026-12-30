# NYC taxis: where the empty cars should go

A taxi only makes money with someone in the back seat, but it costs money every mile it moves. I used a month of New York yellow taxi trips (October 2026, about 4.2 million after cleaning) to look at 3 things:

1. **Which parts of the city collect cars, and which run out?**

   The airports run out. JFK and LaGuardia together have about 5,900 more pickups than drop-offs every day. Midtown fills up with cars in the morning and empties out in the evening.

2. **What's the least driving it would take to move empty cars where they're needed within the same hour?**

   About 77,300 empty miles on a typical weekday, which covers 86% of the need. Nearly half of those miles (47%) are just getting cars to the two airports.

3. **What would a trip cost per mile if the taxi were a robotaxi?**

   About $1.54 per paid mile, but anywhere from $0.49 to $2.97 depending on the assumptions. The price of the car matters most, and empty miles come second.

![Line chart of drop-offs minus pickups by hour for JFK, LaGuardia, Midtown Center and Upper East Side North](output/q1_net_by_hour.png)

The full results, the method and the data cleaning are in [FINDINGS.md](FINDINGS.md).

**Note:** The model knows the demand ahead of time, which a real fleet wouldn't. But it also doesn't let cars wait for a later hour, which could cover more with fewer miles. The robotaxi cost is only part of the real cost: it leaves out insurance, remote support, software, depots and financing. And the data only shows trips that happened, so it can't say how many people failed to get a cab.

## What's in here

- `FINDINGS.md` has the full write-up
- `sql/` has the queries, numbered in the order they run
- `rebalance.py` works out where the empty cars should go
- `make_chart.py` draws the chart
- `run_sql.py` runs the SQL files
- `output/` has the results

I used SQL (DuckDB) and Python. The data is from the [NYC Taxi and Limousine Commission](https://www.nyc.gov/site/tlc/about/tlc-trip-record-data.page).
