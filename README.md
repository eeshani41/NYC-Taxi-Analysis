# Where should empty taxis go, and what would a robotaxi trip cost?

An analysis of 4.2 million New York yellow taxi trips from October 2026, using SQL (DuckDB) and Python.

A taxi earns money only with a passenger aboard, but it costs money on every mile. This project finds where cars end up in the wrong place, works out the fewest empty miles needed to fix it, and estimates what those miles would cost a robotaxi operator.

## Findings

| Question | Answer |
|---|---|
| Where do drop-offs and pickups get out of balance? | JFK and LaGuardia together have about 5,900 more pickups than drop-offs a day. Midtown gains cars in the morning and loses them in the evening. |
| Where should empty cars go? | Mostly to the airports, plus short hops into Midtown and Penn Station. In a best case, this takes about 70,700 empty miles on a weekday. |
| What would a robotaxi trip cost? | About **$1.54 per paid mile** in the middle case, ranging from $0.49 to $2.97. This is a partial cost. |

**The link between them:** in the middle case, cutting empty miles from 44% of driving (Waymo's reported level in California) to the 13% best case found here would lower the cost by about $0.51 per paid mile, or a third.

## 1. Where cars pile up and run short

![Line chart of drop-offs minus pickups by hour for JFK, LaGuardia, Midtown Center and Upper East Side North](output/q1_net_by_hour.png)

- **Airports run short most of the day.** JFK averages 4,809 pickups and 1,159 drop-offs.
- **Midtown Center flips.** It gains about 190 cars an hour at 8am and loses about 285 an hour at 8pm. The pattern is much weaker at weekends.
- **Residential zones do the reverse.** The Upper East Side and Upper West Side lose cars in the morning and gain them in the evening.
- **Large imbalances are consistent.** Zone-hours with a net of 50 or more cars lean the same way on about 30 of 31 days.

Full table: [q1_zone_hour_net.csv](output/q1_zone_hour_net.csv)

## 2. Where empty cars should go

For each hour, spare cars are matched to zones that need them. The solver covers as much need as possible, then picks the fewest miles. Zone-to-zone miles come from distances recorded on real trips.

| Average day | Need covered | Empty miles | Share of all miles driven empty |
|---|---|---|---|
| Weekday, cars used at once | 86% | 77,200 | 14.1% |
| Weekday, cars may wait | 96% | 70,700 | 13.1% |
| Weekend, cars used at once | 88% | 75,800 | 12.2% |
| Weekend, cars may wait | 100% | 74,500 | 12.0% |

The airports take 60% of the weekday empty miles. Almost all the uncovered weekday need is at JFK.

Every move: [q2_moves.csv](output/q2_moves.csv)

## 3. What a robotaxi trip would cost

| Per paid mile | Low | Middle | High |
|---|---|---|---|
| Vehicle | $0.24 | $1.04 | $2.11 |
| Charging | $0.07 | $0.22 | $0.37 |
| Maintenance and tires | $0.10 | $0.18 | $0.22 |
| Cleaning | $0.07 | $0.10 | $0.27 |
| **Total** | **$0.49** | **$1.54** | **$2.97** |
| Average 3.65-mile trip | $1.78 | $5.64 | $10.85 |

Parts may not add up exactly because of rounding. The low and high cases set every input to its best or worst value at once, so they are outer limits.

**Excluded:** insurance, remote support, software, depots and financing. The total is not a full cost and should not be compared with a taxi fare to infer profit.

Vehicle price matters most, followed by empty miles. Every assumption and its source is in [q3_assumptions.csv](output/q3_assumptions.csv). Some have no direct source and are marked "own assumption".

## Data problems found

| Problem | What I did |
|---|---|
| 129,894 trips from one vendor were recorded twice, plus 14,581 refund and other repeat rows | Kept one row per trip |
| One vendor's drop-off time always equals its pickup time (53,546 trips) | Excluded; adding them back changes no zone-hour by more than 5 trips |
| 886 trips lasted over 3 hours | Excluded |
| 35 pickups were dated outside October | Excluded |
| Zero-mile and impossible distances | Kept for counting trips, excluded from mileage |
| Meter blips of 0.1–0.2 miles made distant zones look adjacent | Ignored when estimating zone-to-zone miles |

This took 4,366,094 raw rows down to 4,167,152 trips.

## Limits

- **There is no vehicle ID.** Individual cars can't be followed, so nothing here measures idle time per car.
- **Drop-offs minus pickups is not unmet demand.** It shows where cars gather or drain, not riders who couldn't find one.
- **Yellow taxis only.** The data doesn't cover the wider for-hire market.
- **The empty-mile result is a best case.** It assumes demand is known in advance, moves finish within the hour, and parking is available for up to about 7,800 cars.
- **Zone-to-zone miles may be slightly low,** by about 4% on busy routes and 8% where gaps were filled.
- **Robotaxi costs are uncertain.** Waymo hasn't confirmed its vehicle cost, and its empty-mile figures are from California, not New York.

## Run it yourself

The raw data is not included. Download these from the [NYC TLC trip record page](https://www.nyc.gov/site/tlc/about/tlc-trip-record-data.page) into the project folder:

- `yellow_tripdata_2026-10.parquet`
- `taxi_zone_lookup.csv`

Then, in PowerShell with Python 3.14:

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe run_sql.py sql/02_clean.sql
.\.venv\Scripts\python.exe run_sql.py sql/03_imbalance.sql
.\.venv\Scripts\python.exe run_sql.py sql/04_distances.sql
.\.venv\Scripts\python.exe rebalance.py
.\.venv\Scripts\python.exe run_sql.py sql/05_moves.sql
.\.venv\Scripts\python.exe run_sql.py sql/06_cost.sql
.\.venv\Scripts\python.exe make_chart.py
```

The steps must run in this order. To see the data checks, run `sql/01_profile.sql` and `sql/01b_followup.sql` the same way.

## Files

| File | Purpose |
|---|---|
| `sql/01_profile.sql`, `sql/01b_followup.sql` | Data checks |
| `sql/02_clean.sql` | Cleaning rules |
| `sql/03_imbalance.sql` | Question 1 |
| `sql/04_distances.sql`, `rebalance.py`, `sql/05_moves.sql` | Question 2 |
| `sql/06_cost.sql` | Question 3 |
| `make_chart.py` | Chart |
| `run_sql.py` | Runs the named queries in a SQL file |
