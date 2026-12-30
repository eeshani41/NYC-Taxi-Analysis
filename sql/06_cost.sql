-- Question 3: what would a robotaxi trip cost per mile?
-- This is only PART of the cost. It leaves out insurance, remote support,
-- software, depots and financing.
-- The source for every number below is in output/q3_assumptions.csv.

-- name: build_cases
-- Three sets of assumptions: low cost, middle and high cost.
CREATE OR REPLACE TABLE cases (
  case_name VARCHAR, vehicle_price DOUBLE, lifetime_miles DOUBLE, price_per_kwh DOUBLE, kwh_per_mile DOUBLE,
  maintenance_per_mile DOUBLE, cost_per_cleaning DOUBLE, trips_per_cleaning DOUBLE, empty_share DOUBLE);
INSERT INTO cases VALUES
  ('low',     63000, 300000, 0.22, 0.29, 0.0905, 10, 40, 0.14),
  ('middle', 125000, 215000, 0.39, 0.32, 0.1007, 15, 40, 0.44),
  ('high',   200000, 186000, 0.52, 0.36, 0.1123, 20, 20, 0.49);

-- name: build_tests
-- Start from the middle case and change one assumption at a time,
-- to see which one matters most.
CREATE OR REPLACE TABLE tests AS
SELECT * REPLACE ('Vehicle price, low' AS case_name, 63000 AS vehicle_price) FROM cases WHERE case_name = 'middle'
UNION ALL SELECT * REPLACE ('Vehicle price, high' AS case_name, 200000 AS vehicle_price) FROM cases WHERE case_name = 'middle'
UNION ALL SELECT * REPLACE ('Lifetime, low' AS case_name, 300000 AS lifetime_miles) FROM cases WHERE case_name = 'middle'
UNION ALL SELECT * REPLACE ('Lifetime, high' AS case_name, 186000 AS lifetime_miles) FROM cases WHERE case_name = 'middle'
UNION ALL SELECT * REPLACE ('Charging, low' AS case_name, 0.22 AS price_per_kwh, 0.29 AS kwh_per_mile) FROM cases WHERE case_name = 'middle'
UNION ALL SELECT * REPLACE ('Charging, high' AS case_name, 0.52 AS price_per_kwh, 0.36 AS kwh_per_mile) FROM cases WHERE case_name = 'middle'
UNION ALL SELECT * REPLACE ('Maintenance, low' AS case_name, 0.0905 AS maintenance_per_mile) FROM cases WHERE case_name = 'middle'
UNION ALL SELECT * REPLACE ('Maintenance, high' AS case_name, 0.1123 AS maintenance_per_mile) FROM cases WHERE case_name = 'middle'
UNION ALL SELECT * REPLACE ('Cleaning, low' AS case_name, 10 AS cost_per_cleaning) FROM cases WHERE case_name = 'middle'
UNION ALL SELECT * REPLACE ('Cleaning, high' AS case_name, 20 AS cost_per_cleaning, 20 AS trips_per_cleaning) FROM cases WHERE case_name = 'middle'
UNION ALL SELECT * REPLACE ('Empty miles, low' AS case_name, 0.14 AS empty_share) FROM cases WHERE case_name = 'middle'
UNION ALL SELECT * REPLACE ('Empty miles, high' AS case_name, 0.49 AS empty_share) FROM cases WHERE case_name = 'middle';

-- name: build_costs
-- Work out the cost per paid mile for every case and test.
-- Every mile costs money, but only some miles have a rider. If 44% are empty,
-- 56% are paid, so divide the cost of a mile by 0.56 to get the cost per PAID mile.
-- Cleaning is per trip, so divide it by the average miles in a trip.
CREATE OR REPLACE TABLE costs AS
WITH average_trip AS (
  SELECT avg(miles) AS trip_miles FROM trips_clean WHERE miles_ok),
all_cases AS (
  SELECT * FROM cases UNION ALL SELECT * FROM tests)
SELECT case_name, trip_miles,
       vehicle_price / lifetime_miles / (1 - empty_share) AS vehicle,
       price_per_kwh * kwh_per_mile / (1 - empty_share) AS charging,
       maintenance_per_mile / (1 - empty_share) AS maintenance,
       cost_per_cleaning / trips_per_cleaning / trip_miles AS cleaning
FROM all_cases
CROSS JOIN average_trip;

-- name: cost_by_case
-- The low, middle and high answers.
SELECT case_name, round(vehicle, 2) AS vehicle, round(charging, 2) AS charging,
       round(maintenance, 2) AS maintenance, round(cleaning, 2) AS cleaning,
       round(vehicle + charging + maintenance + cleaning, 2) AS total_per_paid_mile,
       round((vehicle + charging + maintenance + cleaning) * trip_miles, 2) AS cost_per_trip
FROM costs
WHERE case_name IN ('low', 'middle', 'high')
ORDER BY total_per_paid_mile;

-- name: what_matters_most
-- How far each single change moves the answer.
SELECT case_name, round(vehicle + charging + maintenance + cleaning, 2) AS total_per_paid_mile
FROM costs
WHERE case_name NOT IN ('low', 'high')
ORDER BY case_name;
