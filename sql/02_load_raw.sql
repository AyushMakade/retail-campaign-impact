-- ============================================================
-- retail-campaign-impact
-- 02_load_raw.sql  —  load the eight CSVs into the raw layer
-- ============================================================
--
-- Uses \copy (client-side), NOT COPY (server-side).
--
-- Why: server-side COPY is executed by the Postgres service account, which on
-- Windows usually cannot read files under C:\Users\...\Documents. It fails with
-- "could not open file for reading: Permission denied". \copy streams the file
-- from the client instead, so it runs with your own permissions and needs no
-- special grants. This also means \copy will NOT work from pgAdmin's query
-- tool — it is a psql meta-command.
--
-- Run from the REPO ROOT so the relative data/ paths resolve:
--   psql -U postgres -d retail_campaign_impact -f sql/02_load_raw.sql
--
-- Expect causal_data to take a few minutes. The rest are quick.
-- ============================================================

\echo 'Loading transaction_data (2.6M rows)...'
\copy raw.transaction_data FROM 'data/transaction_data.csv' WITH (FORMAT csv, HEADER true)

\echo 'Loading product...'
\copy raw.product FROM 'data/product.csv' WITH (FORMAT csv, HEADER true)

\echo 'Loading hh_demographic...'
\copy raw.hh_demographic FROM 'data/hh_demographic.csv' WITH (FORMAT csv, HEADER true)

\echo 'Loading campaign_desc...'
\copy raw.campaign_desc FROM 'data/campaign_desc.csv' WITH (FORMAT csv, HEADER true)

\echo 'Loading campaign_table...'
\copy raw.campaign_table FROM 'data/campaign_table.csv' WITH (FORMAT csv, HEADER true)

\echo 'Loading coupon...'
\copy raw.coupon FROM 'data/coupon.csv' WITH (FORMAT csv, HEADER true)

\echo 'Loading coupon_redempt...'
\copy raw.coupon_redempt FROM 'data/coupon_redempt.csv' WITH (FORMAT csv, HEADER true)

\echo 'Loading causal_data (36.8M rows — this one takes a few minutes)...'
\copy raw.causal_data FROM 'data/causal_data.csv' WITH (FORMAT csv, HEADER true)


-- ============================================================
-- Verification. Compare against the counts established before the load.
-- A mismatch means something was truncated or a file was wrong.
-- ============================================================

\echo ''
\echo 'Row counts — loaded vs expected:'

SELECT 'transaction_data' AS table_name, count(*) AS loaded, 2595732 AS expected FROM raw.transaction_data
UNION ALL SELECT 'causal_data',     count(*), 36786524 FROM raw.causal_data
UNION ALL SELECT 'coupon',          count(*),   124548 FROM raw.coupon
UNION ALL SELECT 'coupon_redempt',  count(*),     2318 FROM raw.coupon_redempt
UNION ALL SELECT 'hh_demographic',  count(*),      801 FROM raw.hh_demographic
UNION ALL SELECT 'campaign_desc',   count(*),       30 FROM raw.campaign_desc
UNION ALL SELECT 'product',         count(*),     NULL FROM raw.product
UNION ALL SELECT 'campaign_table',  count(*),     NULL FROM raw.campaign_table
ORDER BY loaded DESC;

\echo ''
\echo 'Sanity checks — all three should match the dataset guide:'

SELECT count(DISTINCT household_key) AS households_expected_2500 FROM raw.transaction_data;
SELECT min(day) AS day_min_expected_1, max(day) AS day_max_expected_711,
       min(week_no) AS week_min_expected_1, max(week_no) AS week_max_expected_102
FROM   raw.transaction_data;
SELECT count(*) AS campaigns_expected_30, count(DISTINCT description) AS types_expected_3
FROM   raw.campaign_desc;
