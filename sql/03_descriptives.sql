-- ============================================================
-- retail-campaign-impact
-- 03_descriptives.sql  —  the four descriptives named in the analysis plan
-- ============================================================
--
-- These fill the three PENDING items in the analysis plan, after which the
-- plan is frozen. Every query below is about what the data can SUPPORT —
-- how much history exists, how variable spending is, how many households
-- survive a given filter. NONE of them compare treated against untreated
-- outcomes. That distinction is what keeps the pre-registration honest.
--
-- Objects are created in a throwaway `explore` schema so the raw layer stays
-- untouched and nothing here prejudges the design spec.
--
-- Run from the repo root:
--   psql -U postgres -d retail_campaign_impact -f sql/03_descriptives.sql
-- ============================================================

DROP SCHEMA IF EXISTS explore CASCADE;
CREATE SCHEMA explore;


-- ============================================================
-- CHECK 0 — does week_no follow from day?
--
-- MEASURED, not assumed: week 1 covers only days 1-5, and every week after
-- that is a full 7 starting at day 6. The study began mid-week. So the naive
-- CEIL(day/7) is wrong for roughly two days in seven — it misassigned 202 of
-- the 711 days on the first run. The +2 offset corrects for the short first
-- week. Everything below converts campaign start days to weeks, so this has
-- to hold before anything else is trusted. Expect 0 mismatches.
-- ============================================================
\echo ''
\echo '=== CHECK 0: day -> week mapping (expect 0 mismatches) ==='

SELECT count(*) AS mismatches
FROM  (SELECT DISTINCT day, week_no FROM raw.transaction_data) d
WHERE CEIL((day + 2)::numeric / 7) <> week_no;


-- ============================================================
-- CHECK 1 — the SALES_VALUE formula, from the dunnhumby guide:
--   shelf price = (sales_value - (retail_disc + coupon_match_disc)) / quantity
-- Discounts are stored negative, so subtracting them should RAISE the value.
-- A shelf price below the sales value would contradict the guide.
-- The 3.99 positive maximum on retail_disc is the known oddity to size here.
-- ============================================================
\echo ''
\echo '=== CHECK 1: sales_value vs the guide formula ==='

SELECT
    count(*)                                                         AS total_rows,
    count(*) FILTER (WHERE retail_disc > 0)                          AS positive_retail_disc,
    count(*) FILTER (WHERE coupon_disc > 0)                          AS positive_coupon_disc,
    count(*) FILTER (WHERE coupon_match_disc > 0)                    AS positive_match_disc,
    count(*) FILTER (WHERE sales_value - (retail_disc + coupon_match_disc) < sales_value)
                                                                     AS shelf_below_sales,
    count(*) FILTER (WHERE quantity = 0)                             AS zero_quantity_rows
FROM raw.transaction_data;


-- ============================================================
-- Base objects
-- ============================================================

-- Each household's first campaign, as a day and as a week.
CREATE VIEW explore.first_campaign AS
SELECT ct.household_key,
       MIN(cd.start_day)                          AS first_campaign_day,
       CEIL((MIN(cd.start_day) + 2)::numeric / 7)::int  AS first_campaign_week
FROM   raw.campaign_table ct
JOIN   raw.campaign_desc  cd USING (campaign)
GROUP  BY ct.household_key;

-- Each household's panel span: the week it first appears, through week 101.
-- Week 102 is excluded throughout — it is a partial week (data stops day 711).
CREATE VIEW explore.household_span AS
SELECT household_key,
       MIN(week_no) AS first_week,
       101          AS last_week
FROM   raw.transaction_data
GROUP  BY household_key;

-- One row per household per week from its first appearance to week 101,
-- with spend and trips. Weeks with no shopping appear as zeros; weeks before
-- the household joined the panel do not appear at all.
CREATE VIEW explore.household_week AS
SELECT s.household_key,
       w.week_no,
       COALESCE(t.spend, 0)  AS spend,
       COALESCE(t.trips, 0)  AS trips
FROM        explore.household_span s
CROSS JOIN  generate_series(1, 101) AS w(week_no)
LEFT JOIN  (SELECT household_key,
                   week_no,
                   SUM(sales_value)           AS spend,
                   COUNT(DISTINCT basket_id)  AS trips
            FROM   raw.transaction_data
            GROUP  BY household_key, week_no) t
       ON  t.household_key = s.household_key
      AND  t.week_no       = w.week_no
WHERE  w.week_no BETWEEN s.first_week AND s.last_week;


-- ============================================================
-- DESCRIPTIVE 1 — weeks of history before the first campaign
-- Sets the pre-window, and shows how many households have a usable baseline.
-- "available" counts calendar weeks in the panel; "active" counts weeks with
-- a purchase. Zeros are real data, so availability is the binding constraint.
-- ============================================================
\echo ''
\echo '=== DESCRIPTIVE 1: pre-campaign history per household ==='

WITH pre AS (
    SELECT f.household_key,
           f.first_campaign_week - s.first_week                       AS weeks_available,
           COUNT(*) FILTER (WHERE hw.spend > 0)                       AS weeks_active
    FROM   explore.first_campaign  f
    JOIN   explore.household_span  s  USING (household_key)
    LEFT JOIN explore.household_week hw
           ON hw.household_key = f.household_key
          AND hw.week_no < f.first_campaign_week
    GROUP  BY f.household_key, f.first_campaign_week, s.first_week
)
SELECT count(*)                                                        AS campaigned_households,
       MIN(weeks_available)                                            AS avail_min,
       percentile_cont(0.25) WITHIN GROUP (ORDER BY weeks_available)   AS avail_p25,
       percentile_cont(0.50) WITHIN GROUP (ORDER BY weeks_available)   AS avail_median,
       percentile_cont(0.75) WITHIN GROUP (ORDER BY weeks_available)   AS avail_p75,
       MAX(weeks_available)                                            AS avail_max,
       ROUND(AVG(weeks_active), 1)                                     AS active_mean
FROM   pre;

\echo ''
\echo 'Households with at least N weeks of pre-campaign history:'

WITH pre AS (
    SELECT f.household_key,
           f.first_campaign_week - s.first_week AS weeks_available
    FROM   explore.first_campaign f
    JOIN   explore.household_span s USING (household_key)
)
SELECT n.threshold,
       count(*) FILTER (WHERE weeks_available >= n.threshold) AS households,
       ROUND(100.0 * count(*) FILTER (WHERE weeks_available >= n.threshold)
             / count(*), 1)                                   AS pct
FROM   pre
CROSS JOIN (VALUES (4), (6), (8), (10), (12), (16), (20)) AS n(threshold)
GROUP  BY n.threshold
ORDER  BY n.threshold;


-- ============================================================
-- DESCRIPTIVE 2 — how variable is weekly spend
-- This determines the minimum detectable effect. Two spreads matter:
-- variation WITHIN a household over time (what the design works against)
-- and variation BETWEEN households (which the own-baseline design removes).
-- ============================================================
\echo ''
\echo '=== DESCRIPTIVE 2: weekly spend distribution ==='

SELECT count(*)                                                 AS household_weeks,
       ROUND(AVG(spend), 2)                                     AS mean_weekly_spend,
       ROUND(STDDEV_SAMP(spend), 2)                             AS sd_overall,
       ROUND(percentile_cont(0.50) WITHIN GROUP (ORDER BY spend)::numeric, 2) AS median_weekly_spend,
       ROUND(percentile_cont(0.90) WITHIN GROUP (ORDER BY spend)::numeric, 2) AS p90_weekly_spend,
       ROUND(MAX(spend), 2)                                     AS max_weekly_spend
FROM   explore.household_week;

\echo ''
\echo 'Within-household variation (the spread the design actually works against):'

WITH per_hh AS (
    SELECT household_key,
           AVG(spend)         AS hh_mean,
           STDDEV_SAMP(spend) AS hh_sd
    FROM   explore.household_week
    GROUP  BY household_key
    HAVING count(*) >= 10
)
SELECT count(*)                       AS households,
       ROUND(AVG(hh_mean), 2)         AS avg_household_mean,
       ROUND(AVG(hh_sd), 2)           AS avg_within_household_sd,
       ROUND(STDDEV_SAMP(hh_mean), 2) AS between_household_sd
FROM   per_hh;


-- ============================================================
-- DESCRIPTIVE 3 — households surviving each candidate pre/post threshold
-- Sets the sample size. Post-window availability is capped at week 101.
-- ============================================================
\echo ''
\echo '=== DESCRIPTIVE 3: sample size at each pre/post threshold ==='

WITH win AS (
    SELECT f.household_key,
           f.first_campaign_week - s.first_week AS weeks_pre,
           101 - f.first_campaign_week          AS weeks_post
    FROM   explore.first_campaign f
    JOIN   explore.household_span s USING (household_key)
)
SELECT n.w AS weeks_each_side,
       count(*) FILTER (WHERE weeks_pre >= n.w AND weeks_post >= n.w) AS households,
       ROUND(100.0 * count(*) FILTER (WHERE weeks_pre >= n.w AND weeks_post >= n.w)
             / count(*), 1)                                           AS pct_of_1584
FROM   win
CROSS JOIN (VALUES (4), (6), (8), (10), (12), (16)) AS n(w)
GROUP  BY n.w
ORDER  BY n.w;


-- ============================================================
-- DESCRIPTIVE 4 — how often an active household has a zero-spend week
-- Decides whether the week is the right unit, or whether the series is so
-- sparse that longer blocks (fortnights, months) would be steadier.
-- ============================================================
\echo ''
\echo '=== DESCRIPTIVE 4: zero-spend weeks ==='

SELECT count(*)                                              AS household_weeks,
       count(*) FILTER (WHERE spend = 0)                     AS zero_weeks,
       ROUND(100.0 * count(*) FILTER (WHERE spend = 0)
             / count(*), 1)                                  AS pct_zero
FROM   explore.household_week;

\echo ''
\echo 'Per-household zero rate — how many households are mostly silent:'

WITH z AS (
    SELECT household_key,
           ROUND(100.0 * count(*) FILTER (WHERE spend = 0) / count(*), 1) AS pct_zero
    FROM   explore.household_week
    GROUP  BY household_key
)
SELECT ROUND(percentile_cont(0.25) WITHIN GROUP (ORDER BY pct_zero)::numeric, 1) AS p25,
       ROUND(percentile_cont(0.50) WITHIN GROUP (ORDER BY pct_zero)::numeric, 1) AS median,
       ROUND(percentile_cont(0.75) WITHIN GROUP (ORDER BY pct_zero)::numeric, 1) AS p75,
       count(*) FILTER (WHERE pct_zero >= 75)                                    AS hh_silent_75pct_plus
FROM   z;

\echo ''
\echo 'Done. The explore schema can be dropped with: DROP SCHEMA explore CASCADE;'
