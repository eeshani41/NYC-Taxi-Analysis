-- Step 1 follow-up: what are the repeated trips and the zero-mile trips?

-- name: repeat_types
-- Rows sharing vendor, times, zones and distance, grouped by what they look like.
WITH g AS (
  SELECT VendorID, tpep_pickup_datetime, tpep_dropoff_datetime, PULocationID, DOLocationID, trip_distance,
         count(*) AS n,
         count(*) FILTER (fare_amount < 0) AS neg,
         count(*) FILTER (payment_type = 0) AS app_rows,
         count(DISTINCT coalesce(request_source, 'none')) AS sources,
         count(DISTINCT fare_amount) AS fares
  FROM trips GROUP BY ALL HAVING count(*) > 1)
SELECT VendorID, n AS copies, neg > 0 AS has_negative,
       CASE WHEN app_rows = 0 THEN 'all standard' WHEN app_rows = n THEN 'all type 0' ELSE 'mixed' END AS row_mix,
       sources, fares, count(*) AS groups, sum(n - 1) AS extra_rows
FROM g GROUP BY ALL ORDER BY extra_rows DESC LIMIT 25;

-- name: repeat_sample
-- A few repeated trips without negative fares, side by side.
WITH g AS (
  SELECT VendorID, tpep_pickup_datetime, tpep_dropoff_datetime, PULocationID, DOLocationID, trip_distance
  FROM trips GROUP BY ALL HAVING count(*) > 1 AND min(fare_amount) >= 0),
s AS (SELECT * FROM g ORDER BY hash(tpep_pickup_datetime, PULocationID, DOLocationID) LIMIT 6)
SELECT t.VendorID AS v, t.tpep_pickup_datetime AS pickup, t.tpep_dropoff_datetime AS dropoff,
       t.PULocationID AS pu, t.DOLocationID AS dof, t.trip_distance AS mi, t.passenger_count AS pax,
       t.payment_type AS pay, t.fare_amount AS fare, t.tip_amount AS tip, t.total_amount AS total, t.request_source AS src
FROM trips t JOIN s USING (VendorID, tpep_pickup_datetime, tpep_dropoff_datetime, PULocationID, DOLocationID, trip_distance)
ORDER BY pickup, pu, dof, src;

-- name: vendor1_pairs
-- Match every vendor 1 type 0 row to a standard row for the same trip.
WITH app AS (SELECT * FROM trips WHERE VendorID = 1 AND payment_type = 0),
     std AS (SELECT * FROM trips WHERE VendorID = 1 AND payment_type <> 0)
SELECT (SELECT count(*) FROM app) AS app_rows,
       count(*) AS matched_pairs,
       count(*) FILTER (a.fare_amount = s.fare_amount) AS same_fare,
       count(*) FILTER (a.total_amount = s.total_amount) AS same_total,
       count(*) FILTER (a.tip_amount = s.tip_amount) AS same_tip,
       string_agg(DISTINCT s.payment_type::VARCHAR, ', ') AS partner_payment_types,
       string_agg(DISTINCT s.RatecodeID::VARCHAR, ', ') AS partner_rate_codes
FROM app a JOIN std s USING (VendorID, tpep_pickup_datetime, tpep_dropoff_datetime, PULocationID, DOLocationID, trip_distance);
-- name: zero_miles
-- Zero-mile trips by source, with typical length in minutes.
SELECT VendorID, payment_type, request_source, count(*) AS trips,
       count(*) FILTER (trip_distance = 0) AS zero_mi,
       round(100.0 * count(*) FILTER (trip_distance = 0) / count(*), 1) AS pct_zero,
       median(date_diff('second', tpep_pickup_datetime, tpep_dropoff_datetime)) FILTER (trip_distance = 0) / 60.0 AS zero_mi_median_min,
       median(fare_amount) FILTER (trip_distance = 0) AS zero_mi_median_fare
FROM trips GROUP BY ALL HAVING count(*) FILTER (trip_distance = 0) > 100 ORDER BY zero_mi DESC;

-- name: vendor7
-- Vendor 7 share by day, to see whether the missing drop-off time is constant.
SELECT min(tpep_pickup_datetime) AS first_trip, max(tpep_pickup_datetime) AS last_trip,
       count(DISTINCT tpep_pickup_datetime::DATE) AS days, count(*) AS trips,
       round(100.0 * count(*) / (SELECT count(*) FROM trips), 2) AS pct_of_all
FROM trips WHERE VendorID = 7;
