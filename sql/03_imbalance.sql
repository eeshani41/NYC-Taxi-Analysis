-- Question 1: by zone and hour, where do drop-offs exceed pickups, and the reverse?
-- net = drop-offs minus pickups. Above zero: cars pile up. Below zero: cars run short.

-- name: build_events
-- Turn each trip into two rows: one for its pickup and one for its drop-off.
-- Zones 264 and 265 mean "unknown" and "outside NYC", so they are left out.
CREATE OR REPLACE TABLE events AS
SELECT pu AS zone_id, pickup_at::DATE AS day, hour(pickup_at) AS hr, 1 AS pickups, 0 AS dropoffs
FROM trips_clean
WHERE pu NOT IN (264, 265)
UNION ALL
SELECT dof, dropoff_at::DATE, hour(dropoff_at), 0, 1
FROM trips_clean
WHERE dof NOT IN (264, 265) AND dropoff_at < '2026-11-01';

-- name: build_daily
-- Count pickups and drop-offs for each zone, day and hour.
CREATE OR REPLACE TABLE daily AS
SELECT zone_id, day, hr, sum(pickups) AS pickups, sum(dropoffs) AS dropoffs,
       sum(dropoffs) - sum(pickups) AS net,
       dayofweek(day) IN (0, 6) AS is_weekend      -- 0 is Sunday, 6 is Saturday
FROM events
GROUP BY zone_id, day, hr;

-- name: build_zone_hour
-- Average the days together. October 2026 had 31 days: 22 weekdays and 9 weekend days.
-- Dividing by the number of days (not using avg) counts days with no trips as zero.
CREATE OR REPLACE TABLE zone_hour AS
SELECT d.zone_id, z.Borough AS borough, z.Zone AS zone, d.hr,
       sum(d.pickups) / 31 AS pickups,
       sum(d.dropoffs) / 31 AS dropoffs,
       sum(d.net) / 31 AS net,
       sum(CASE WHEN is_weekend THEN 0 ELSE d.net END) / 22 AS net_weekday,
       sum(CASE WHEN is_weekend THEN d.net ELSE 0 END) / 9 AS net_weekend
FROM daily d
JOIN zones z ON z.LocationID = d.zone_id
GROUP BY d.zone_id, z.Borough, z.Zone, d.hr;

-- name: check_totals
-- Every trip should be counted, in an unknown zone, or dropped off after October.
SELECT (SELECT count(*) FROM trips_clean) AS clean_trips,
       (SELECT sum(pickups) FROM events) AS pickups_counted,
       (SELECT count(*) FROM trips_clean WHERE pu IN (264, 265)) AS pickups_unknown_zone,
       (SELECT sum(dropoffs) FROM events) AS dropoffs_counted,
       (SELECT count(*) FROM trips_clean WHERE dof IN (264, 265)) AS dropoffs_unknown_zone,
       (SELECT count(*) FROM trips_clean WHERE dof NOT IN (264, 265) AND dropoff_at >= '2026-11-01') AS dropoffs_after_october;

-- name: pile_up
-- The 20 zones and hours where cars pile up most.
SELECT zone, borough, hr, round(pickups) AS pickups, round(dropoffs) AS dropoffs, round(net) AS net,
       round(net_weekday) AS weekday, round(net_weekend) AS weekend
FROM zone_hour
ORDER BY zone_hour.net DESC
LIMIT 20;

-- name: run_short
-- The 20 zones and hours where cars run shortest.
SELECT zone, borough, hr, round(pickups) AS pickups, round(dropoffs) AS dropoffs, round(net) AS net,
       round(net_weekday) AS weekday, round(net_weekend) AS weekend
FROM zone_hour
ORDER BY zone_hour.net
LIMIT 20;

-- name: whole_day
-- Add up all 24 hours to see which zones run shortest over a full day.
SELECT zone, borough, round(sum(pickups)) AS total_pickups, round(sum(dropoffs)) AS total_dropoffs,
       round(sum(net)) AS total_net
FROM zone_hour
GROUP BY zone_id, zone, borough
ORDER BY total_net
LIMIT 12;

-- name: consistency
-- For the biggest gaps (50 or more cars), on how many of the 31 days did the
-- zone lean the same way as its average?
WITH same_way AS (
  SELECT d.zone_id, d.hr, count(*) AS days
  FROM daily d
  JOIN zone_hour a ON a.zone_id = d.zone_id AND a.hr = d.hr
  WHERE abs(a.net) >= 50 AND sign(d.net) = sign(a.net)
  GROUP BY d.zone_id, d.hr)
SELECT count(*) AS big_gaps, round(avg(days), 1) AS average_days_same_way
FROM same_way;

-- name: vendor7_test
-- Vendor 7 was removed because it has no real drop-off time. Put it back using
-- the typical trip length between the same zones, and see if the answer changes.
WITH typical AS (
  SELECT pu, dof, median(minutes) AS typical_minutes FROM trips_clean GROUP BY pu, dof),
vendor7 AS (
  SELECT t.pu, t.dof, t.pickup_at,
         t.pickup_at + to_minutes(coalesce(typical_minutes, 15)::BIGINT) AS dropoff_at
  FROM trips_dedup t
  LEFT JOIN typical USING (pu, dof)
  WHERE vendor = 7),
vendor7_events AS (
  SELECT pu AS zone_id, hour(pickup_at) AS hr, -1 AS net FROM vendor7
  UNION ALL
  SELECT dof, hour(dropoff_at), 1 FROM vendor7),
change AS (
  SELECT zone_id, hr, sum(net) / 31 AS change_in_net FROM vendor7_events GROUP BY zone_id, hr)
SELECT round(max(abs(change_in_net)), 1) AS largest_change,
       count(*) FILTER (abs(net) >= 5 AND sign(net) <> sign(net + change_in_net)) AS directions_flipped
FROM zone_hour
JOIN change USING (zone_id, hr);

-- name: export
-- Save the averages for every zone and hour.
COPY (SELECT zone_id, borough, zone, hr AS hour, round(pickups, 2) AS pickups, round(dropoffs, 2) AS dropoffs,
             round(net, 2) AS net, round(net_weekday, 2) AS net_weekday, round(net_weekend, 2) AS net_weekend
      FROM zone_hour
      ORDER BY zone_id, hr) TO 'output/q1_zone_hour_net.csv' (HEADER);
