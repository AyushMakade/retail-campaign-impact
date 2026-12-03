-- ============================================================
-- retail-campaign-impact
-- 01_create_raw.sql  —  raw layer: the eight source CSVs, as received
-- ============================================================
--
-- Principle: the raw layer mirrors the source exactly. Column order matches
-- each CSV's header order (COPY matches by position, not by name), and no
-- cleaning, renaming or type-tightening happens here. Everything that needs
-- fixing is fixed in staging, where it can be re-run without re-loading.
--
-- All column names are lowercase and unquoted. Postgres folds unquoted
-- identifiers to lowercase, so queries can be written in any case:
--   SELECT SALES_VALUE FROM raw.transaction_data WHERE WEEK_NO >= 16;
-- works identically to the lowercase form.
--
-- Run from the repo root:
--   psql -U postgres -d retail_campaign_impact -f sql/01_create_raw.sql
-- ============================================================

CREATE SCHEMA IF NOT EXISTS raw;

DROP TABLE IF EXISTS raw.transaction_data;
DROP TABLE IF EXISTS raw.causal_data;
DROP TABLE IF EXISTS raw.product;
DROP TABLE IF EXISTS raw.hh_demographic;
DROP TABLE IF EXISTS raw.campaign_desc;
DROP TABLE IF EXISTS raw.campaign_table;
DROP TABLE IF EXISTS raw.coupon;
DROP TABLE IF EXISTS raw.coupon_redempt;


-- ------------------------------------------------------------
-- transaction_data  —  one row per product per basket
-- expected: 2,595,732 rows
-- ------------------------------------------------------------
CREATE TABLE raw.transaction_data (
    household_key       integer,
    basket_id           bigint,          -- 11+ digits, will not fit integer
    day                 integer,         -- 1 to 711; no calendar date exists
    product_id          integer,
    quantity            integer,
    sales_value         numeric(10,2),   -- already net of retailer-funded discount
    store_id            integer,
    retail_disc         numeric(10,2),   -- negative; the retailer's loyalty discount
    trans_time          integer,         -- HHMM, leading zero lost (0631 -> 631)
    week_no             integer,         -- 1 to 102
    coupon_disc         numeric(10,2),   -- negative; manufacturer coupon, reimbursed
    coupon_match_disc   numeric(10,2)    -- negative; retailer matching a coupon
);


-- ------------------------------------------------------------
-- causal_data  —  one row per product per store per week
-- expected: 36,786,524 rows. The largest table by far.
-- display and mailer are TEXT: they mix digits and letters ('0','5','A','D').
-- ------------------------------------------------------------
CREATE TABLE raw.causal_data (
    product_id  integer,
    store_id    integer,
    week_no     integer,
    display     text,
    mailer      text
);


-- ------------------------------------------------------------
-- product  —  one row per product
-- ------------------------------------------------------------
CREATE TABLE raw.product (
    product_id            integer,
    manufacturer          integer,
    department            text,
    brand                 text,          -- National / Private
    commodity_desc        text,
    sub_commodity_desc    text,
    curr_size_of_product  text           -- '22 LB', '15 OZ' — not numeric
);


-- ------------------------------------------------------------
-- hh_demographic  —  one row per household. Only 801 of 2,500.
-- Column order is the file's own and is deliberately odd:
-- classification_5 precedes classification_4, household_key is last.
-- All values are masked labels, so TEXT throughout (classification_4
-- includes '5+', which is not an integer).
-- expected: 801 rows
-- ------------------------------------------------------------
CREATE TABLE raw.hh_demographic (
    classification_1    text,            -- age band, ordinal
    classification_2    text,            -- marital status
    classification_3    text,            -- income band, ordinal
    homeowner_desc      text,            -- fully labelled
    classification_5    text,            -- household composition
    classification_4    text,            -- household size
    kid_category_desc   text,            -- fully labelled
    household_key       integer
);


-- ------------------------------------------------------------
-- campaign_desc  —  one row per campaign
-- expected: 30 rows
-- ------------------------------------------------------------
CREATE TABLE raw.campaign_desc (
    description  text,                   -- TypeA / TypeB / TypeC
    campaign     integer,
    start_day    integer,
    end_day      integer
);


-- ------------------------------------------------------------
-- campaign_table  —  one row per household per campaign
-- description duplicates campaign_desc.description (denormalised,
-- verified consistent — zero mismatches)
-- ------------------------------------------------------------
CREATE TABLE raw.campaign_table (
    description    text,
    household_key  integer,
    campaign       integer
);


-- ------------------------------------------------------------
-- coupon  —  one row per coupon per product per campaign
-- expected: 124,548 rows, of which 5,164 are exact duplicates
-- (1,135 distinct coupons, 1,397 coupon-campaign pairs)
-- ------------------------------------------------------------
CREATE TABLE raw.coupon (
    coupon_upc  bigint,                  -- 11 digits, will not fit integer
    product_id  integer,
    campaign    integer
);


-- ------------------------------------------------------------
-- coupon_redempt  —  one redemption event
-- expected: 2,318 rows (2,304 distinct household-day-coupon combinations)
-- ------------------------------------------------------------
CREATE TABLE raw.coupon_redempt (
    household_key  integer,
    day            integer,
    coupon_upc     bigint,
    campaign       integer
);
