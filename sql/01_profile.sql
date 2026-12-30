-- Step 1: data-quality profile. Views `trips` and `zones` are created by run_sql.py.
-- Each query starts with a "-- name:" line so it can be run on its own.

-- name: nulls
-- Missing values per column.
SELECT column_name, null_percentage, approx_unique, min, max
FROM (SUMMARIZE trips);

-- name: null_block
-- Do the missing values fall on the same rows?
SELECT VendorID, payment_type, request_source,
       count(*) AS trips,
       count(*) FILTER (passenger_count IS NULL) AS null_passengers,
       count(*) FILTER (RatecodeID IS NULL) AS null_ratecode,
       count(*) FILTER (Airport_fee IS NULL) AS null_airport_fee
FROM trips GROUP BY ALL ORDER BY trips DESC;

-- name: dates
-- Trips that start or end outside October 2026.
SELECT count(*) FILTER (tpep_pickup_datetime < '2026-10-01') AS pickup_before,
       count(*) FILTER (tpep_pickup_datetime >= '2026-11-01') AS pickup_after,
       count(*) FILTER (tpep_dropoff_datetime < '2026-10-01') AS dropoff_before,
       count(*) FILTER (tpep_dropoff_datetime >= '2026-11-01') AS dropoff_after,
       min(tpep_pickup_datetime) AS first_pickup,
       max(tpep_pickup_datetime) AS last_pickup
FROM trips;

-- name: daily
-- Trips per day, and how many distinct hours have any trip.
SELECT tpep_pickup_datetime::DATE AS day, dayname(tpep_pickup_datetime) AS dow,
       count(*) AS trips, count(DISTINCT hour(tpep_pickup_datetime)) AS hours_seen
FROM trips
WHERE tpep_pickup_datetime >= '2026-10-01' AND tpep_pickup_datetime < '2026-11-01'
GROUP BY ALL ORDER BY day;

-- name: durations
-- Trip-length problems, by vendor.
SELECT VendorID, count(*) AS trips,
       count(*) FILTER (tpep_dropoff_datetime < tpep_pickup_datetime) AS negative,
       count(*) FILTER (tpep_dropoff_datetime = tpep_pickup_datetime) AS zero,
       count(*) FILTER (date_diff('second', tpep_pickup_datetime, tpep_dropoff_datetime) BETWEEN 1 AND 59) AS under_1_min,
       count(*) FILTER (date_diff('minute', tpep_pickup_datetime, tpep_dropoff_datetime) > 180) AS over_3_hours,
       count(*) FILTER (date_diff('minute', tpep_pickup_datetime, tpep_dropoff_datetime) >= 1380) AS near_24_hours,
       median(date_diff('second', tpep_pickup_datetime, tpep_dropoff_datetime)) / 60.0 AS median_minutes
FROM trips GROUP BY VendorID ORDER BY trips DESC;

-- name: distances
-- Distance and implied-speed problems, by vendor.
SELECT VendorID,
       count(*) FILTER (trip_distance < 0) AS negative,
       count(*) FILTER (trip_distance = 0) AS zero,
       count(*) FILTER (trip_distance = 0 AND PULocationID <> DOLocationID) AS zero_but_zone_changed,
       count(*) FILTER (trip_distance > 100) AS over_100_mi,
       max(trip_distance) AS max_mi,
       median(trip_distance) AS median_mi,
       count(*) FILTER (tpep_dropoff_datetime > tpep_pickup_datetime
         AND trip_distance / (date_diff('second', tpep_pickup_datetime, tpep_dropoff_datetime) / 3600.0) > 80) AS over_80_mph
FROM trips GROUP BY VendorID ORDER BY VendorID;

-- name: zones
-- Unknown (264), outside-NYC (265) and unmatched zone IDs.
SELECT count(*) FILTER (PULocationID = 264) AS pu_264, count(*) FILTER (DOLocationID = 264) AS do_264,
       count(*) FILTER (PULocationID = 265) AS pu_265, count(*) FILTER (DOLocationID = 265) AS do_265,
       count(*) FILTER (PULocationID IN (264,265) OR DOLocationID IN (264,265)) AS trips_affected,
       count(*) FILTER (PULocationID = 1) AS pu_newark, count(*) FILTER (DOLocationID = 1) AS do_newark,
       count(*) FILTER (PULocationID NOT IN (SELECT LocationID FROM zones)) AS pu_unmatched,
       count(*) FILTER (DOLocationID NOT IN (SELECT LocationID FROM zones)) AS do_unmatched
FROM trips;

-- name: zone_lookup
-- Duplicate IDs or names in the lookup, and zones with no trips.
SELECT 'rows' AS check_name, count(*)::VARCHAR AS result FROM zones
UNION ALL SELECT 'duplicate IDs', (count(*) - count(DISTINCT LocationID))::VARCHAR FROM zones
UNION ALL SELECT 'shared name: ' || Zone, string_agg(LocationID::VARCHAR, ', ' ORDER BY LocationID)
          FROM zones GROUP BY Borough, Zone HAVING count(*) > 1
UNION ALL SELECT 'zones with no pickups or drop-offs', coalesce(string_agg(LocationID::VARCHAR, ', ' ORDER BY LocationID), 'none')
          FROM zones WHERE LocationID NOT IN (SELECT PULocationID FROM trips)
                       AND LocationID NOT IN (SELECT DOLocationID FROM trips);

-- name: money
-- Negative and extreme charges, by payment type.
SELECT payment_type, count(*) AS trips,
       count(*) FILTER (fare_amount < 0) AS negative_fare,
       count(*) FILTER (fare_amount = 0) AS zero_fare,
       count(*) FILTER (total_amount < 0) AS negative_total,
       count(*) FILTER (fare_amount > 500) AS fare_over_500,
       max(fare_amount) AS max_fare
FROM trips GROUP BY payment_type ORDER BY trips DESC;

-- name: duplicates
-- Exact repeats, and trips recorded twice as a charge plus its reversal.
WITH g AS (
  SELECT VendorID, tpep_pickup_datetime, tpep_dropoff_datetime, PULocationID, DOLocationID, trip_distance,
         count(*) AS n, count(*) FILTER (fare_amount < 0) AS neg, count(*) FILTER (fare_amount > 0) AS pos
  FROM trips GROUP BY ALL)
SELECT (SELECT count(*) FROM trips) - (SELECT count(*) FROM (SELECT DISTINCT * FROM trips)) AS exact_duplicate_rows,
       sum(n - 1) FILTER (n > 1) AS extra_rows_same_trip,
       count(*) FILTER (neg > 0 AND pos > 0) AS charge_and_reversal_groups,
       sum(neg) FILTER (pos = 0) AS negative_rows_without_match
FROM g;

-- name: codes
-- Values used in the coded columns.
SELECT 'VendorID' AS col, VendorID::VARCHAR AS value, count(*) AS trips FROM trips GROUP BY ALL
UNION ALL SELECT 'RatecodeID', RatecodeID::VARCHAR, count(*) FROM trips GROUP BY ALL
UNION ALL SELECT 'store_and_fwd_flag', store_and_fwd_flag, count(*) FROM trips GROUP BY ALL
UNION ALL SELECT 'passenger_count', passenger_count::VARCHAR, count(*) FROM trips GROUP BY ALL
UNION ALL SELECT 'request_source', request_source, count(*) FROM trips GROUP BY ALL
ORDER BY col, trips DESC;
