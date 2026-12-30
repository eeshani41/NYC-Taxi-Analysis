-- Step 2: apply the agreed cleaning rules. Raw files are never modified.

-- name: build_trips_dedup
-- One row per trip, October pickups only. When a trip was recorded more than
-- once, keep the standard, non-refund row.
-- row_number() numbers the copies of each trip 1, 2, 3... and QUALIFY keeps number 1.
CREATE OR REPLACE TABLE trips_dedup AS
SELECT VendorID AS vendor, tpep_pickup_datetime AS pickup_at, tpep_dropoff_datetime AS dropoff_at,
       PULocationID AS pu, DOLocationID AS dof, trip_distance AS miles, fare_amount AS fare,
       date_diff('second', tpep_pickup_datetime, tpep_dropoff_datetime) / 60.0 AS minutes
FROM trips
WHERE tpep_pickup_datetime >= '2026-10-01' AND tpep_pickup_datetime < '2026-11-01'
QUALIFY row_number() OVER (
  PARTITION BY VendorID, tpep_pickup_datetime, tpep_dropoff_datetime, PULocationID, DOLocationID, trip_distance
  ORDER BY (fare_amount < 0), (payment_type = 0), total_amount DESC) = 1;

-- name: build_trips_clean
-- Drop vendor 7 (no real drop-off time) and trips over 3 hours.
-- miles_ok marks trips whose distance can be trusted.
CREATE OR REPLACE TABLE trips_clean AS
SELECT *, coalesce(miles > 0 AND miles <= 100 AND minutes > 0 AND miles / nullif(minutes / 60.0, 0) <= 80, false) AS miles_ok
FROM trips_dedup
WHERE vendor <> 7 AND minutes <= 180;

-- name: check_clean
-- Row counts after each rule.
SELECT (SELECT count(*) FROM trips) AS raw_rows,
       (SELECT count(*) FROM trips WHERE tpep_pickup_datetime >= '2026-10-01' AND tpep_pickup_datetime < '2026-11-01') AS in_october,
       (SELECT count(*) FROM trips_dedup) AS after_dedup,
       (SELECT count(*) FROM trips_dedup WHERE vendor = 7) AS vendor_7_removed,
       (SELECT count(*) FROM trips_dedup WHERE vendor <> 7 AND minutes > 180) AS over_3h_removed,
       (SELECT count(*) FROM trips_clean) AS clean_trips,
       (SELECT count(*) FROM trips_clean WHERE miles_ok) AS usable_miles,
       (SELECT count(*) FROM trips_clean WHERE fare < 0) AS negative_fares_left;
