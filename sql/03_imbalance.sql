-- Question 1: by zone and hour, where do drop-offs exceed pickups, and the reverse?
-- net = drop-offs minus pickups. Positive: cars accumulate. Negative: cars drain.

-- name: build_events
-- Turn each trip into two events: a pickup in one zone and hour, and a drop-off
-- in another. Zones 264/265 are unknown or outside NYC, so they are left out.
CREATE OR REPLACE TABLE events AS
SELECT pu AS zone_id, pickup_at::DATE AS day, hour(pickup_at) AS hr, 1 AS pickups, 0 AS dropoffs
FROM trips_clean WHERE pu NOT IN (264, 265)
UNION ALL
SELECT dof, dropoff_at::DATE, hour(dropoff_at), 0, 1
FROM trips_clean WHERE dof NOT IN (264, 265);

-- name: build_zone_hour
-- Average per day for every zone and clock hour. days_same_direction counts the
-- October days on which that zone-hour leaned the same way as its average.
CREATE OR REPLACE TABLE zone_hour AS
WITH daily AS (
  SELECT z.LocationID AS zone_id, d.day, h.hr,
         coalesce(sum(e.pickups), 0) AS pickups, coalesce(sum(e.dropoffs), 0) AS dropoffs
  FROM zones z
  CROSS JOIN (SELECT unnest(generate_series(DATE '2026-10-01', DATE '2026-10-31', INTERVAL 1 DAY))::DATE AS day) d
  CROSS JOIN range(24) h(hr)
  LEFT JOIN events e ON e.zone_id = z.LocationID AND e.day = d.day AND e.hr = h.hr
  WHERE z.LocationID NOT IN (264, 265)
  GROUP BY ALL),
avgs AS (
  SELECT *, avg(dropoffs - pickups) OVER (PARTITION BY zone_id, hr) AS mean_net FROM daily)
SELECT a.zone_id, z.Borough AS borough, z.Zone AS zone, a.hr,
       avg(pickups) AS pickups, avg(dropoffs) AS dropoffs, avg(dropoffs - pickups) AS net,
       avg(dropoffs - pickups) FILTER (isodow(day) <= 5) AS net_weekday,
       avg(dropoffs - pickups) FILTER (isodow(day) >= 6) AS net_weekend,
       count(*) FILTER (sign(dropoffs - pickups) = sign(mean_net) AND mean_net <> 0) AS days_same_direction
FROM avgs a JOIN zones z ON z.LocationID = a.zone_id
GROUP BY ALL;

-- name: check_totals
-- Every trip should be accounted for: counted, unknown zone, or after midnight on 1 Nov.
SELECT (SELECT count(*) FROM trips_clean) AS clean_trips,
       round(31 * sum(pickups))::BIGINT AS pickups_counted,
       (SELECT count(*) FROM trips_clean WHERE pu IN (264, 265)) AS pickups_unknown_zone,
       round(31 * sum(dropoffs))::BIGINT AS dropoffs_counted,
       (SELECT count(*) FROM trips_clean WHERE dof IN (264, 265)) AS dropoffs_unknown_zone,
       (SELECT count(*) FROM trips_clean WHERE dof NOT IN (264, 265) AND dropoff_at >= '2026-11-01') AS dropoffs_nov,
       count(*) AS zone_hours
FROM zone_hour;

-- name: accumulate
-- Zone-hours where cars pile up most.
SELECT zone, borough, hr, round(pickups) AS pickups, round(dropoffs) AS dropoffs, round(net) AS net,
       round(net_weekday) AS weekday, round(net_weekend) AS weekend, days_same_direction AS days
FROM zone_hour ORDER BY zone_hour.net DESC LIMIT 20;

-- name: drain
-- Zone-hours where cars drain most.
SELECT zone, borough, hr, round(pickups) AS pickups, round(dropoffs) AS dropoffs, round(net) AS net,
       round(net_weekday) AS weekday, round(net_weekend) AS weekend, days_same_direction AS days
FROM zone_hour ORDER BY zone_hour.net LIMIT 20;

-- name: zones_daily
-- Largest whole-day gains and losses by zone.
WITH z AS (SELECT zone_id, zone, borough, sum(pickups) AS pickups, sum(dropoffs) AS dropoffs, sum(net) AS net,
                  sum(net) FILTER (net > 0) AS gain_hours, sum(net) FILTER (net < 0) AS drain_hours
           FROM zone_hour GROUP BY ALL)
SELECT zone, borough, round(pickups) AS pickups, round(dropoffs) AS dropoffs, round(net) AS net,
       round(gain_hours) AS gain_hours, round(drain_hours) AS drain_hours
FROM z QUALIFY row_number() OVER (ORDER BY z.net) <= 12 OR row_number() OVER (ORDER BY z.net DESC) <= 12
ORDER BY z.net;

-- name: flippers
-- Zones that swing most between draining and accumulating within a day.
SELECT zone, borough, arg_min(hr, net) AS worst_drain_hr, round(min(net)) AS drain,
       arg_max(hr, net) AS worst_pileup_hr, round(max(net)) AS pileup
FROM zone_hour GROUP BY ALL HAVING min(net) < -10 AND max(net) > 10
ORDER BY least(-min(net), max(net)) DESC LIMIT 12;

-- name: boroughs
-- Net by borough and hour.
PIVOT (SELECT hr, borough, net FROM zone_hour) ON borough USING round(sum(net)) ORDER BY hr;

-- name: vendor7_test
-- Put vendor 7 back, estimating its drop-off time from the typical duration of
-- other trips between the same zones, and see how much the answer moves.
WITH typical AS (SELECT pu, dof, median(minutes) AS m FROM trips_clean GROUP BY ALL),
v7 AS (SELECT t.pu, t.dof, t.pickup_at, t.pickup_at + to_seconds(60 * coalesce(m, 15)) AS dropoff_at
       FROM trips_dedup t LEFT JOIN typical USING (pu, dof) WHERE vendor = 7),
delta AS (SELECT zone_id, hr, sum(n) / 31.0 AS d FROM (
            SELECT pu AS zone_id, hour(pickup_at) AS hr, -1 AS n FROM v7
            UNION ALL SELECT dof, hour(dropoff_at), 1 FROM v7) GROUP BY ALL)
SELECT corr(net, net + coalesce(d, 0)) AS correlation,
       round(max(abs(coalesce(d, 0))), 1) AS largest_change,
       count(*) FILTER (abs(net) >= 5) AS zone_hours_over_5,
       count(*) FILTER (abs(net) >= 5 AND sign(net) <> sign(net + coalesce(d, 0))) AS of_those_direction_flipped
FROM zone_hour LEFT JOIN delta USING (zone_id, hr);

-- name: consistency
-- How dependable the direction is, by size of the imbalance.
SELECT CASE WHEN abs(net) >= 50 THEN '50+' WHEN abs(net) >= 20 THEN '20-50' WHEN abs(net) >= 5 THEN '5-20' ELSE 'under 5' END AS size,
       count(*) AS zone_hours, count(*) FILTER (net > 0) AS accumulating, count(*) FILTER (net < 0) AS draining,
       round(avg(days_same_direction), 1) AS avg_days_of_31
FROM zone_hour GROUP BY 1 ORDER BY min(abs(net)) DESC;

-- name: export
-- Save the full aggregated table (no raw trips) for the project.
COPY (SELECT zone_id, borough, zone, hr AS hour, round(pickups, 2) AS pickups, round(dropoffs, 2) AS dropoffs,
             round(net, 2) AS net, round(net_weekday, 2) AS net_weekday, round(net_weekend, 2) AS net_weekend, days_same_direction
      FROM zone_hour ORDER BY zone_id, hr) TO 'output/q1_zone_hour_net.csv' (HEADER);
