-- Question 2, part 2: summarize the moves. Run rebalance.py first.

-- name: covered
-- How much of the need was covered, and how many empty miles did it take?
WITH need AS (
  SELECT 'weekday' AS day_type, sum(-net_weekday) AS cars_needed FROM zone_hour WHERE net_weekday < 0
  UNION ALL
  SELECT 'weekend', sum(-net_weekend) FROM zone_hour WHERE net_weekend < 0),
moved AS (
  SELECT day_type, sum(cars) AS cars_moved, sum(cars * miles_each) AS empty_miles
  FROM moves
  GROUP BY day_type)
SELECT day_type, round(cars_needed) AS cars_needed, round(cars_moved) AS cars_moved,
       round(100 * cars_moved / cars_needed, 1) AS pct_covered,
       round(empty_miles) AS empty_miles, round(empty_miles / cars_moved, 1) AS miles_per_move
FROM need
JOIN moved USING (day_type)
ORDER BY day_type;

-- name: empty_share
-- Empty miles as a share of all miles driven.
WITH paid AS (
  SELECT CASE WHEN dayofweek(pickup_at) IN (0, 6) THEN 'weekend' ELSE 'weekday' END AS day_type,
         count(*) / count(DISTINCT pickup_at::DATE) AS trips_per_day,
         avg(CASE WHEN miles_ok THEN miles END) AS miles_per_trip
  FROM trips_clean
  GROUP BY 1),
empty AS (
  SELECT day_type, sum(cars * miles_each) AS empty_miles FROM moves GROUP BY day_type)
SELECT day_type, round(trips_per_day) AS trips_per_day, round(miles_per_trip, 2) AS miles_per_trip,
       round(empty_miles) AS empty_miles,
       round(100 * empty_miles / (empty_miles + trips_per_day * miles_per_trip), 1) AS pct_empty
FROM paid
JOIN empty USING (day_type)
ORDER BY day_type;

-- name: destinations
-- Where the empty miles go on a weekday.
SELECT z.Zone AS to_zone, round(sum(cars)) AS total_cars, round(sum(cars * miles_each)) AS empty_miles,
       round(100 * sum(cars * miles_each) / (SELECT sum(cars * miles_each) FROM moves WHERE day_type = 'weekday'), 1) AS pct_of_miles
FROM moves m
JOIN zones z ON z.LocationID = m.to_zone
WHERE day_type = 'weekday'
GROUP BY m.to_zone, z.Zone
ORDER BY empty_miles DESC
LIMIT 10;

-- name: not_covered
-- Which zones still need cars on a weekday after all the moves?
WITH need AS (
  SELECT zone_id, zone, sum(-net_weekday) AS needed FROM zone_hour WHERE net_weekday < 0 GROUP BY zone_id, zone),
arrived AS (
  SELECT to_zone AS zone_id, sum(cars) AS arrived FROM moves WHERE day_type = 'weekday' GROUP BY to_zone)
SELECT zone, round(needed) AS needed, round(coalesce(arrived, 0)) AS arrived,
       round(needed - coalesce(arrived, 0)) AS still_needed
FROM need
LEFT JOIN arrived USING (zone_id)
ORDER BY still_needed DESC
LIMIT 10;

-- name: biggest_moves
-- The 20 biggest moves on a weekday.
SELECT m.hour, f.Zone AS from_zone, t.Zone AS to_zone, round(m.cars) AS cars, round(m.miles_each, 1) AS miles_each
FROM moves m
JOIN zones f ON f.LocationID = m.from_zone
JOIN zones t ON t.LocationID = m.to_zone
WHERE m.day_type = 'weekday'
ORDER BY m.cars DESC
LIMIT 20;

-- name: export
-- Save every move, with zone names.
COPY (SELECT m.day_type, m.hour, f.Zone AS from_zone, t.Zone AS to_zone,
             m.from_zone AS from_id, m.to_zone AS to_id,
             round(m.cars, 2) AS cars, round(m.miles_each, 2) AS miles_each
      FROM moves m
      JOIN zones f ON f.LocationID = m.from_zone
      JOIN zones t ON t.LocationID = m.to_zone
      ORDER BY m.day_type, m.hour, m.from_zone, m.to_zone) TO 'output/q2_moves.csv' (HEADER);
