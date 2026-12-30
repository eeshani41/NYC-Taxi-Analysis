# Full findings

This is the detail behind the [README](README.md): the results for each question, how I cleaned the data, and what the numbers can't tell you.

## 1. Where cars pile up

![Line chart of drop-offs minus pickups by hour for JFK, LaGuardia, Midtown Center and Upper East Side North](output/q1_net_by_hour.png)

I counted drop-offs minus pickups for every zone and hour. Above zero, cars are collecting. Below zero, they're leaving faster than they arrive.

Midtown works like a tide. Midtown Center gains about 190 cars an hour at 8am, when people are heading to work, then loses about 285 an hour at 8pm. The Upper East and Upper West Sides do the opposite. On weekends, most of the Midtown pattern disappears.

JFK doesn't balance out at all. It averages 4,809 pickups a day and only 1,159 drop-offs.

The big gaps aren't flukes, either. Where a zone is off by 50 or more cars in an hour, it leans the same way on about 30 of the 31 days.

The numbers for every zone and hour are in [q1_zone_hour_net.csv](output/q1_zone_hour_net.csv).

## 2. Where the empty cars should go

This one is an optimization problem: match spare cars to the zones that need them, cover as much of the need as possible, and drive the fewest miles doing it. For distances between zones, I used what taxis actually drove on real trips.

I ran it two ways. In one, a spare car has to be used in the hour it shows up. In the other, it can park and wait until it's needed.

| | Need covered | Empty miles per day | Share of all miles |
|---|---|---|---|
| Weekday, no waiting | 86% | 77,200 | 14.1% |
| Weekday, waiting allowed | 96% | 70,700 | 13.1% |
| Weekend, no waiting | 88% | 75,800 | 12.2% |
| Weekend, waiting allowed | 100% | 74,500 | 12.0% |

Letting cars wait covers more of the need with less driving. The part of the weekday need that still isn't covered is almost all at JFK.

Every move is in [q2_moves.csv](output/q2_moves.csv).

## 3. What a robotaxi trip would cost

| Per paid mile | Low | Middle | High |
|---|---|---|---|
| Vehicle | $0.24 | $1.04 | $2.11 |
| Charging | $0.07 | $0.22 | $0.37 |
| Maintenance and tires | $0.10 | $0.18 | $0.22 |
| Cleaning | $0.07 | $0.10 | $0.27 |
| **Total** | **$0.49** | **$1.54** | **$2.97** |
| Average trip (3.65 miles) | $1.78 | $5.64 | $10.85 |

(Some columns are off by a cent because of rounding.)

This isn't the full cost. It doesn't include insurance, remote support, software, depots or financing, so please don't subtract it from a taxi fare and call the rest profit.

The price of the car matters most, and empty miles come second. The middle case assumes 44% of miles are empty, which is about what Waymo has reported in California. Getting that down to the 13% from part 2 would save up to $0.51 per paid mile. A real fleet wouldn't save that much, because Waymo's number includes driving to pick up each rider and mine only counts moves between zones. The low case uses 13% too, so $0.49 is probably too low.

The assumptions and where they came from are in [q3_assumptions.csv](output/q3_assumptions.csv). A few are my own guesses, and they're labeled that way.

## Cleaning the data

The raw file has 4,366,094 rows and I kept 4,167,152. The main problems:

- 129,894 trips from one vendor were in there twice, once as a normal trip and once as an app trip. Another 14,581 rows were refunds or other repeats. I kept one row per trip.
- One vendor records the same time for pickup and drop-off on every trip (53,546 of them), so I couldn't tell when those trips ended and left them out. Adding them back with estimated times doesn't move any zone and hour by more than 5 trips.
- I dropped 886 trips longer than three hours and 35 that weren't from October.
- Some trips have zero miles or impossible distances. They still count as trips, but I didn't use their mileage.
- Some "trips" are only 0.1 or 0.2 miles long, which made Richmond Hill look like it was next door to JFK. I ignored those when working out distances.

## What this can't tell you

- There's no vehicle ID in the data, so I can't follow a single car or say how long it sat idle.
- A zone running short of cars isn't the same as people failing to get one. The data only shows trips that happened.
- It's yellow taxis only, so no Uber or Lyft cars.
- The empty miles in part 2 are a best case. The model knows the demand ahead of time, assumes each move is done within the hour, and lets up to about 7,800 cars park at once.
- My distances probably run a little low, by about 4% on busy routes and 8% on ones where I had to fill gaps.
- Nobody outside Waymo knows what its cars really cost, and California isn't New York.
