-- Question 2, part 2: read the solved moves (run rebalance.py first).

-- name: by_hour
-- Cars needed, moved and still missing each hour, when spare cars may wait.
SELECT day_type, hour, round(needed) AS needed, round(spare) AS spare, round(arriving) AS moved_in,
       round(unmet) AS unmet, round(parked) AS parked, round(empty_miles) AS empty_miles,
       round(empty_miles / nullif(arriving, 0), 1) AS miles_per_move
FROM move_hours WHERE version = 'wait' ORDER BY day_type, hour;

-- name: top_per_hour
-- The two largest moves in each weekday hour.
SELECT m.hour, f.Zone AS from_zone, t.Zone AS to_zone, round(cars, 1) AS cars, round(miles_each, 1) AS miles_each
FROM moves m JOIN zones f ON f.LocationID = m.from_zone JOIN zones t ON t.LocationID = m.to_zone
WHERE day_type = 'weekday' AND version = 'wait'
QUALIFY row_number() OVER (PARTITION BY m.hour ORDER BY m.cars DESC) <= 2 ORDER BY m.hour, m.cars DESC;

-- name: destinations
-- Where moved cars go over the day, and what they cost in miles.
WITH d AS (SELECT day_type, to_zone, sum(cars) AS cars, sum(cars * miles_each) AS mi
           FROM moves WHERE version = 'wait' GROUP BY 1, 2),
r AS (SELECT *, row_number() OVER (PARTITION BY day_type ORDER BY mi DESC) AS rn,
             100 * mi / sum(mi) OVER (PARTITION BY day_type) AS pct FROM d)
SELECT day_type, z.Zone AS to_zone, round(cars) AS cars, round(mi) AS empty_miles,
       round(mi / cars, 1) AS miles_per_move, round(pct, 1) AS pct_of_miles
FROM r JOIN zones z ON z.LocationID = to_zone WHERE rn <= 8 ORDER BY day_type, rn;

-- name: airport_sources
-- Which zones feed the airports.
WITH s AS (SELECT day_type, to_zone, from_zone, sum(cars) AS cars, sum(cars * miles_each) / sum(cars) AS mi
           FROM moves WHERE version = 'wait' AND to_zone IN (132, 138) GROUP BY 1, 2, 3),
r AS (SELECT *, row_number() OVER (PARTITION BY day_type, to_zone ORDER BY cars DESC) AS rn FROM s)
SELECT day_type, t.Zone AS airport, f.Borough AS from_borough, f.Zone AS from_zone, round(cars) AS cars, round(mi, 1) AS miles_each
FROM r JOIN zones f ON f.LocationID = from_zone JOIN zones t ON t.LocationID = to_zone
WHERE rn <= 5 ORDER BY day_type, airport, rn;
-- name: empty_ratio
-- Repositioning miles against paid miles, per average day.
WITH paid AS (
  SELECT CASE WHEN isodow(pickup_at) <= 5 THEN 'weekday' ELSE 'weekend' END AS day_type,
         count(*) / count(DISTINCT pickup_at::DATE) AS trips,
         avg(miles) FILTER (miles_ok) AS miles_per_trip FROM trips_clean GROUP BY 1)
SELECT version, day_type, round(trips) AS trips_per_day, round(miles_per_trip, 2) AS paid_miles_per_trip,
       round(sum(empty_miles)) AS empty_miles, round(sum(empty_miles) / trips, 2) AS empty_miles_per_trip,
       round(100 * sum(empty_miles) / (sum(empty_miles) + trips * miles_per_trip), 1) AS pct_miles_empty
FROM move_hours JOIN paid USING (day_type) GROUP BY version, day_type, trips, miles_per_trip ORDER BY ALL;
