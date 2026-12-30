-- Question 3: what would a robotaxi trip cost per mile, on the chosen assumptions?
-- PARTIAL operating cost: excludes insurance, remote support, software, depots and financing.

-- name: build_assumptions
-- One row per input, with low-cost, middle and high-cost values and the source.
CREATE OR REPLACE TABLE assumptions AS
SELECT * FROM (VALUES
  ('vehicle_price',     63000,  125000, 200000, 'Low: $38k base car + $25k hardware, before tariffs and final assembly (carnewschina.com). Middle and high: estimates in thenextweb.com, May 2026. Not confirmed by Waymo.'),
  ('resale_value',      0,      0,      0,      'Own assumption: no resale history for used robotaxis.'),
  ('lifetime_miles',    300000, 215000, 186000, 'Low: own assumption. Middle: UT Austin SAEV study (TRB 2018). High: 300,000 km, Boesch et al. (ETH Zurich, 2018).'),
  ('price_per_kwh',     0.22,   0.39,   0.52,   'Low: EIA, NY commercial average, Oct 2026 (preliminary). Middle: NYC DOT fast chargers. High: NYPA fast chargers (nyc.gov/plugnyc).'),
  ('kwh_per_mile',      0.29,   0.32,   0.36,   'EPA combined ratings, 2026 Hyundai Ioniq 5 trims (energystar.gov).'),
  ('maintenance_per_mile', 0.0905, 0.1007, 0.1123, 'AAA Your Driving Costs 2025, electric vehicles: medium sedan, average, pickup.'),
  ('cost_per_cleaning', 10,     15,     20,     'Middle: 15 CHF, treated as about $15, Boesch et al. (2018). Low and high: own assumptions.'),
  ('trips_per_cleaning', 40,    40,     20,     'Low and middle: Boesch et al. (2018). High: own assumption.'),
  ('empty_share',       0.13,   0.44,   0.49,   'Low: question 2 best case. Middle: Waymo California since mid-2025 (Findings, 2026). High: Waymo California, Sept 2026.')
) AS t(input, low, middle, high, source);

-- name: build_trip_facts
-- Average paid miles and metered fare per trip, from the cleaned October trips.
CREATE OR REPLACE TABLE trip_facts AS
SELECT avg(miles) AS paid_miles, avg(fare) FILTER (fare > 0 AND fare <= 500) AS metered_fare
FROM trips_clean WHERE miles_ok;

-- name: build_cost_macro
-- Cost per paid mile. Every mile costs vehicle wear, energy and maintenance, but
-- only (1 - empty share) of miles carry a rider, so those costs are divided by it.
-- Cleaning happens per trip, so it is spread over the paid miles of a trip.
CREATE OR REPLACE MACRO cost_per_paid_mile(price, resale, life, kwh_price, kwh_mi, maint, clean, clean_trips, empty, paid_mi) AS
  ((price - resale) / life + kwh_price * kwh_mi + maint) / (1 - empty) + clean / clean_trips / paid_mi;

-- name: build_cases
-- Lay the assumptions out with one row per case.
CREATE OR REPLACE TABLE cases AS
WITH long AS (UNPIVOT (SELECT input, low::DOUBLE AS low, middle::DOUBLE AS middle, high::DOUBLE AS high FROM assumptions)
              ON low, middle, high INTO NAME case_name VALUE v)
PIVOT long ON input USING first(v) GROUP BY case_name;

-- name: cost_by_case
-- Cost per paid mile, split by component, and cost per average trip.
SELECT case_name, round(paid_miles, 2) AS paid_mi,
       round((vehicle_price - resale_value) / lifetime_miles, 3) AS vehicle_per_driven_mi,
       round(price_per_kwh * kwh_per_mile, 3) AS charging_per_driven_mi,
       round(maintenance_per_mile, 3) AS maint_per_driven_mi,
       round((vehicle_price - resale_value) / lifetime_miles / (1 - empty_share), 2) AS vehicle,
       round(price_per_kwh * kwh_per_mile / (1 - empty_share), 2) AS charging,
       round(maintenance_per_mile / (1 - empty_share), 2) AS maintenance,
       round(cost_per_cleaning / trips_per_cleaning / paid_miles, 2) AS cleaning,
       round(cost_per_paid_mile(vehicle_price, resale_value, lifetime_miles, price_per_kwh, kwh_per_mile, maintenance_per_mile, cost_per_cleaning, trips_per_cleaning, empty_share, paid_miles), 2) AS total_per_paid_mi,
       round(paid_miles * cost_per_paid_mile(vehicle_price, resale_value, lifetime_miles, price_per_kwh, kwh_per_mile, maintenance_per_mile, cost_per_cleaning, trips_per_cleaning, empty_share, paid_miles), 2) AS per_trip,
       round(metered_fare / paid_miles, 2) AS taxi_fare_per_mi
FROM cases, trip_facts ORDER BY total_per_paid_mi;

-- name: sensitivity
-- Move one group of inputs at a time to its low or high value, keeping the rest at middle.
WITH groups(name, k) AS (VALUES ('Vehicle price', 1), ('Vehicle lifetime', 2), ('Charging', 3), ('Maintenance', 4), ('Cleaning', 5), ('Empty miles', 6)),
r AS (
  SELECT g.name, c.case_name, cost_per_paid_mile(
      CASE k WHEN 1 THEN c.vehicle_price ELSE m.vehicle_price END, m.resale_value,
      CASE k WHEN 2 THEN c.lifetime_miles ELSE m.lifetime_miles END,
      CASE k WHEN 3 THEN c.price_per_kwh ELSE m.price_per_kwh END,
      CASE k WHEN 3 THEN c.kwh_per_mile ELSE m.kwh_per_mile END,
      CASE k WHEN 4 THEN c.maintenance_per_mile ELSE m.maintenance_per_mile END,
      CASE k WHEN 5 THEN c.cost_per_cleaning ELSE m.cost_per_cleaning END,
      CASE k WHEN 5 THEN c.trips_per_cleaning ELSE m.trips_per_cleaning END,
      CASE k WHEN 6 THEN c.empty_share ELSE m.empty_share END, paid_miles) AS cost
  FROM groups g, cases c, cases m, trip_facts WHERE m.case_name = 'middle')
SELECT name AS assumption, round(max(cost) FILTER (case_name = 'low'), 2) AS at_low, round(max(cost) FILTER (case_name = 'middle'), 2) AS at_middle,
       round(max(cost) FILTER (case_name = 'high'), 2) AS at_high, round(max(cost) - min(cost), 2) AS swing
FROM r GROUP BY name ORDER BY max(cost) - min(cost) DESC;

-- name: export_assumptions
-- Save the assumptions with their sources.
COPY assumptions TO 'output/q3_assumptions.csv' (HEADER);
