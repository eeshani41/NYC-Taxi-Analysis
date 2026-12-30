-- Question 2, part 1: miles between zones, taken from recorded trips.

-- name: build_pair_miles
-- Typical (median) recorded distance between each pair of zones.
-- The median is the middle value, so a few odd trips don't affect it much.
-- Trips in both directions are pooled, and meter blips (under 0.3 miles or
-- 2 minutes) are ignored: on some airport and outer-borough pairs they
-- outnumber real trips and made zones miles apart look adjacent.
CREATE OR REPLACE TABLE pair_miles AS
WITH both_ways AS (
  SELECT pu AS from_zone, dof AS to_zone, miles FROM trips_clean WHERE miles_ok AND miles >= 0.3 AND minutes >= 2
  UNION ALL
  SELECT dof, pu, miles FROM trips_clean WHERE miles_ok AND miles >= 0.3 AND minutes >= 2)
SELECT from_zone, to_zone, count(*) AS trips, median(miles) AS miles
FROM both_ways
WHERE from_zone <> to_zone AND from_zone NOT IN (264, 265) AND to_zone NOT IN (264, 265)
GROUP BY ALL;

-- name: spot_checks
-- Familiar routes, to compare against a map.
SELECT f.Zone AS a, t.Zone AS b, trips, round(miles, 2) AS miles
FROM pair_miles JOIN zones f ON f.LocationID = from_zone JOIN zones t ON t.LocationID = to_zone
WHERE (from_zone, to_zone) IN ((161,132),(161,138),(132,138),(219,132),(197,132),(70,138),(129,138),(223,138),(236,161),(74,75))
ORDER BY miles DESC;

-- name: coverage
-- How many of the possible zone pairs have enough trips to trust.
SELECT count(*) AS pairs_seen, count(*) FILTER (trips >= 10) AS pairs_10_plus,
       (SELECT count(*) * (count(*) - 1) FROM zones WHERE LocationID NOT IN (264, 265)) AS possible_pairs,
       round(100.0 * sum(trips) FILTER (trips >= 10) / sum(trips), 1) AS pct_trips_in_10_plus
FROM pair_miles;
