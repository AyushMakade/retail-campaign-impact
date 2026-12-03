-- ============================================================
-- retail-campaign-impact
-- 04_pretrends_gate.sql  —  the feasibility gate
-- ============================================================
--
-- THE QUESTION: before any campaign arrived, were treated households moving
-- in parallel with households not yet reached? If yes, the design holds. If
-- no, the causal claim is not supportable and the project reshapes NOW,
-- before the warehouse and dashboard are built around it.
--
-- WHAT THIS DELIBERATELY DOES NOT SHOW: anything at or after event week 0.
-- Seeing the treatment effect before confirming the design is valid would
-- contaminate any decision to adjust it — you cannot honestly change a method
-- once you know which way the change moves the answer. Pre-treatment weeks
-- contain no treatment effect by construction, so looking at them costs
-- nothing. That asymmetry is the whole basis of the pre-registration.
--
-- HOW TO READ IT: the `difference` column is what matters, and only its
-- STABILITY, not its level. A constant gap is fine — treated households may
-- simply spend more. A gap that DRIFTS across event weeks -12 to -1 means
-- treated households were already pulling away before anything happened, and
-- the design cannot separate that from a campaign effect.
--
-- Depends on the views built by 03_descriptives.sql. Re-run that first if the
-- explore schema has been dropped.
--
-- Run from the repo root:
--   psql -U postgres -d retail_campaign_impact -f sql/04_pretrends_gate.sql
-- ============================================================

\echo ''
\echo '=== PRE-TRENDS GATE: event weeks -12 to -1 only ==='
\echo ''

WITH ev AS (
    -- Treated households placed on event time: weeks relative to their own
    -- first campaign. Negative means before it.
    SELECT hw.household_key,
           hw.week_no,
           hw.spend,
           hw.week_no - fc.first_campaign_week AS event_week
    FROM   explore.household_week  hw
    JOIN   explore.first_campaign  fc USING (household_key)
),
common AS (
    -- The common time pattern: mean spend in each CALENDAR week among
    -- households not yet treated in that week, plus those never treated.
    -- This is what would have happened anyway.
    SELECT hw.week_no,
           AVG(hw.spend) AS common_spend
    FROM        explore.household_week  hw
    LEFT JOIN   explore.first_campaign  fc USING (household_key)
    WHERE  fc.first_campaign_week IS NULL
       OR  hw.week_no < fc.first_campaign_week
    GROUP  BY hw.week_no
)
SELECT ev.event_week,
       COUNT(DISTINCT ev.household_key)              AS households,
       ROUND(AVG(ev.spend), 2)                       AS treated_mean,
       ROUND(AVG(c.common_spend), 2)                 AS comparison_mean,
       ROUND(AVG(ev.spend - c.common_spend), 2)      AS difference
FROM   ev
JOIN   common c ON c.week_no = ev.week_no
WHERE  ev.event_week BETWEEN -12 AND -1
GROUP  BY ev.event_week
ORDER  BY ev.event_week;

\echo ''
\echo 'Drift test: the difference in the earliest third vs the latest third'
\echo 'of the pre-period. A large gap between them is the warning sign.'
\echo ''

WITH ev AS (
    SELECT hw.household_key, hw.week_no, hw.spend,
           hw.week_no - fc.first_campaign_week AS event_week
    FROM   explore.household_week  hw
    JOIN   explore.first_campaign  fc USING (household_key)
),
common AS (
    SELECT hw.week_no, AVG(hw.spend) AS common_spend
    FROM        explore.household_week  hw
    LEFT JOIN   explore.first_campaign  fc USING (household_key)
    WHERE  fc.first_campaign_week IS NULL
       OR  hw.week_no < fc.first_campaign_week
    GROUP  BY hw.week_no
)
SELECT CASE WHEN ev.event_week BETWEEN -12 AND -9 THEN 'weeks -12 to -9 (early)'
            WHEN ev.event_week BETWEEN  -8 AND -5 THEN 'weeks  -8 to -5 (middle)'
            ELSE                                       'weeks  -4 to -1 (late)'
       END                                        AS period,
       ROUND(AVG(ev.spend - c.common_spend), 2)   AS difference,
       COUNT(*)                                   AS household_weeks
FROM   ev
JOIN   common c ON c.week_no = ev.week_no
WHERE  ev.event_week BETWEEN -12 AND -1
GROUP  BY 1
ORDER  BY 1;
