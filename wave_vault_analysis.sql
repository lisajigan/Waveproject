
-- ================================================
-- Wave Vault Analysis
-- Author: Johnson Akinpelumi
-- Tool: MotherDuck / DuckDB
-- Submitted: August 2025
-- ================================================

--------------------------------------------------------------------------------------------------------------------------------------------------------------------------


-- ===============================================
-- Block 1: Data Scoping & Cleaning
-- Purpose:
--   Define the clean, analysis-ready base table.
--   Ensures consistent date granularity, removes
--   test/anomalous records, and creates a foundation
--   for trustworthy metrics.
-- ===============================================

WITH raw_data AS (
    SELECT 
        vt.TRANSACTION_ID,
        vt.STATE,
        vt.LOCK_UNLOCK_INITIATOR,
        DATE_TRUNC('day', vt.WHEN_ENTERED) AS event_day,
        vt.WHEN_ENTERED
    FROM vault_transactions vt
    WHERE vt.WHEN_ENTERED IS NOT NULL
      AND vt.TRANSACTION_ID > 0
      -- Remove obvious test/system records to avoid skewing KPIs
      AND NOT LOWER(vt.LOCK_UNLOCK_INITIATOR) LIKE '%test%'
)
SELECT *
FROM raw_data;

--------------------------------------------------------------------------------------------------------------------------------------------------------------------------

-- ===============================================
-- Block 2: Metric Foundations & Feature Engineering
-- Purpose:
--   Create enriched metrics from cleaned transactions.
--   Add derived fields to support unlock behavior, staffing, and retention analysis.
-- ===============================================

WITH raw_data AS (
    SELECT 
        vt.TRANSACTION_ID,
        -- vt.USER_ID,
        vt.VAULT_ID,
        -- vt.AMOUNT,         -- Just in case we have the data in the future
        -- vt.CURRENCY,       -- Just in case we have the data in the future   
        vt.STATE,
        vt.LOCK_UNLOCK_INITIATOR,
        -- vt.TRANSACTION_TYPE --Just in case we have the data in the future
        vt.WHEN_ENTERED,
        DATE_TRUNC('day', vt.WHEN_ENTERED) AS event_day
    FROM vault_transactions vt
    WHERE vt.WHEN_ENTERED IS NOT NULL
      AND vt.TRANSACTION_ID > 0
      -- Remove obvious test/system records
      AND NOT LOWER(vt.LOCK_UNLOCK_INITIATOR) LIKE '%test%'
),

enriched_data AS (
    SELECT 
        *,
        
        -- Success/Failure flags (placeholder logic)
        CASE WHEN STATE ILIKE 'completed' THEN 1 ELSE 0 END AS is_successful,
        CASE WHEN STATE ILIKE 'failed' THEN 1 ELSE 0 END AS is_failed,

        -- Group unlock initiator into high-level channel categories
        CASE
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%support%' THEN 'SUPPORT'
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%ivr%'     THEN 'IVR'
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%user%'    THEN 'USER'
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%chat%'    THEN 'CHATBOT'
            ELSE 'OTHER'
        END AS unlock_channel,

        -- Timestamp expansions for behavior + staffing modeling
        EXTRACT(dow FROM WHEN_ENTERED)  AS txn_day_of_week,   -- 0 = Sunday
        EXTRACT(hour FROM WHEN_ENTERED) AS txn_hour           -- 0–23
        
    FROM raw_data
)

-- Output for inspection (preview structure only)
SELECT * FROM enriched_data
LIMIT 100;

--------------------------------------------------------------------------------------------------------------------------------------------------------------------------


-- ===============================================
-- Block 3: Daily KPI Aggregates
-- Purpose:
--   Aggregate core product metrics per day to support:
--   - Q1 (early unlock patterns)
--   - Q2 (channel mix, IVR impact)
--   - Q3 (staffing & unlock timing)
-- ===============================================

WITH raw_data AS (
    SELECT 
        vt.TRANSACTION_ID,
        vt.STATE,
        vt.VAULT_ID,
        vt.STATE,
        vt.LOCK_UNLOCK_INITIATOR,
        vt.WHEN_ENTERED,
        vt.WHEN_SUPPOSED_TO_UNLOCK,
        DATE_TRUNC('day', vt.WHEN_ENTERED) AS event_day
    FROM vault_transactions vt
    WHERE vt.WHEN_ENTERED IS NOT NULL
      AND vt.TRANSACTION_ID > 0
      AND NOT LOWER(vt.LOCK_UNLOCK_INITIATOR) LIKE '%test%'
),

enriched_data AS (
    SELECT 
        *,
        -- Channel groupings
        CASE
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%support%' THEN 'SUPPORT'
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%ivr%'     THEN 'IVR'
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%user%'    THEN 'USER'
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%chat%'    THEN 'CHATBOT'
             WHEN LOCK_UNLOCK_INITIATOR ILIKE '%time%'    THEN 'TIME'
            ELSE 'OTHER'
        END AS unlock_channel,

        -- Early unlock flag (requires WHEN_SUPPOSED_TO_UNLOCK)
        CASE 
            WHEN STATE = 'UNLOCKED' AND WHEN_SUPPOSED_TO_UNLOCK IS NOT NULL AND WHEN_ENTERED < WHEN_SUPPOSED_TO_UNLOCK
            THEN 1 ELSE 0
        END AS is_early_unlock
    FROM raw_data
),

unlocks_only AS (
    SELECT *
    FROM enriched_data
    WHERE STATE = 'UNLOCKED'
),

-- Core KPI Aggregation
daily_kpis AS (
    SELECT
        event_day,

        -- Volume
        COUNT(*) AS total_unlocks,

        -- Channel volume
        COUNT(*) FILTER (WHERE unlock_channel = 'SUPPORT') AS support_unlocks,
        COUNT(*) FILTER (WHERE unlock_channel = 'IVR')     AS ivr_unlocks,
        COUNT(*) FILTER (WHERE unlock_channel = 'USER')    AS user_unlocks,
        COUNT(*) FILTER (WHERE unlock_channel = 'CHATBOT') AS chatbot_unlocks,
        COUNT(*) FILTER (WHERE unlock_channel = 'TIME')   AS time,
        COUNT(*) FILTER (WHERE unlock_channel = 'OTHER')   AS other_unlocks,

        -- Early unlocks
        COUNT(*) FILTER (WHERE is_early_unlock = 1) AS early_unlocks,

        -- Share metrics
        ROUND(100.0 * COUNT(*) FILTER (WHERE unlock_channel = 'SUPPORT') / COUNT(*), 2) AS pct_support_unlocks,
        ROUND(100.0 * COUNT(*) FILTER (WHERE is_early_unlock = 1) / COUNT(*), 2)        AS pct_early_unlocks

    FROM unlocks_only
    GROUP BY 1
    ORDER BY 1
)

SELECT * FROM daily_kpis;


--------------------------------------------------------------------------------------------------------------------------------------------------------------------------

-- ===============================================
-- Block 4.1: Early Unlocks by Channel
-- Purpose:
--   Show which unlock channels (e.g., SUPPORT, IVR, USER)
--   are more likely to result in early unlocks.
-- ===============================================

WITH raw_data AS (
    SELECT 
        *,
        DATE_TRUNC('day', WHEN_ENTERED) AS event_day
    FROM vault_transactions
    WHERE WHEN_ENTERED IS NOT NULL
      AND TRANSACTION_ID > 0
      AND NOT LOWER(LOCK_UNLOCK_INITIATOR) LIKE '%test%'
),

enriched_data AS (
    SELECT 
        *,
        CASE
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%support%' THEN 'SUPPORT'
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%INTERACTIVE_VOICE_RESPONSE%'     THEN 'IVR'
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%CUSTOMER%'    THEN 'USER'
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%CHATBOT%'    THEN 'CHATBOT'
            WHEN LOCK_UNLOCK_INITIATOR ILIKE '%TIME%'    THEN 'TIME'
            ELSE 'OTHER'
        END AS unlock_channel,

        CASE 
            WHEN STATE = 'UNLOCKED' 
              AND WHEN_SUPPOSED_TO_UNLOCK IS NOT NULL 
              AND WHEN_ENTERED < WHEN_SUPPOSED_TO_UNLOCK
            THEN 1 ELSE 0 
        END AS is_early_unlock
FROM raw_data
)
SELECT 
  unlock_channel,
  COUNT(*) AS total_unlocks,
  COUNT(*) FILTER (WHERE is_early_unlock = 1) AS early_unlocks,
  ROUND(100.0 * COUNT(*) FILTER (WHERE is_early_unlock = 1) / COUNT(*), 2) AS pct_early_unlocks
FROM enriched_data
WHERE STATE = 'UNLOCKED'
GROUP BY unlock_channel
ORDER BY pct_early_unlocks DESC;

-- DEBUGGING VALIDATION (Manual Check of Early Unlocks)
-- ----------------------------------------------------
-- Purpose: Verify whether SUPPORT unlocks are truly "early" or if the 
-- intended unlock date (WHEN_SUPPOSED_TO_UNLOCK) was overwritten during manual intervention.
SELECT 
  TRANSACTION_ID,
  LOCK_UNLOCK_INITIATOR,
  WHEN_ENTERED AS actual_unlock_time,
  WHEN_SUPPOSED_TO_UNLOCK AS intended_unlock_time
FROM vault_transactions
WHERE 
  STATE = 'UNLOCKED'
  AND LOCK_UNLOCK_INITIATOR ILIKE '%support%'
  AND WHEN_ENTERED IS NOT NULL
  AND WHEN_SUPPOSED_TO_UNLOCK IS NOT NULL
LIMIT 50;
--
-- Observation: For SUPPORT unlocks, actual unlock times (WHEN_ENTERED) consistently occurred 
-- *before* the intended unlock times (WHEN_SUPPOSED_TO_UNLOCK), confirming genuine early unlocks.
--
-- Outcome: We trust the use of WHEN_SUPPOSED_TO_UNLOCK and include all channels 
-- (SUPPORT, IVR, USER, CHATBOT, OTHER) in our early unlock flag logic

-- ===============================================
-- Block 4.2: Early Unlocks by Day of Week
-- Purpose:
--   Identify which days users are most likely to break their Vaults early.
--   Supports behavioral insight and potential UX timing for nudges.
-- ===============================================

WITH raw_data AS (
  SELECT *,
         EXTRACT(dow FROM WHEN_ENTERED) AS txn_day_of_week  -- 0 = Sunday
  FROM vault_transactions
  WHERE WHEN_ENTERED IS NOT NULL
    AND TRANSACTION_ID > 0
    AND NOT LOWER(LOCK_UNLOCK_INITIATOR) LIKE '%test%'
),

enriched_data AS (
  SELECT *,
         CASE
           WHEN LOCK_UNLOCK_INITIATOR = 'SUPPORT' THEN 'SUPPORT'
           WHEN LOCK_UNLOCK_INITIATOR = 'INTERACTIVE_VOICE_RESPONSE' THEN 'IVR'
           WHEN LOCK_UNLOCK_INITIATOR = 'CUSTOMER' THEN 'USER'
           WHEN LOCK_UNLOCK_INITIATOR = 'CHATBOT' THEN 'CHATBOT'
           ELSE 'OTHER'
         END AS unlock_channel,

         CASE 
           WHEN STATE = 'UNLOCKED'
             AND WHEN_SUPPOSED_TO_UNLOCK IS NOT NULL
             AND WHEN_ENTERED < WHEN_SUPPOSED_TO_UNLOCK
           THEN 1 ELSE 0
         END AS is_early_unlock
  FROM raw_data
)

SELECT 
  txn_day_of_week,
  COUNT(*) AS total_unlocks,
  COUNT(*) FILTER (WHERE is_early_unlock = 1) AS early_unlocks,
  ROUND(100.0 * COUNT(*) FILTER (WHERE is_early_unlock = 1) / COUNT(*), 2) AS pct_early_unlocks
FROM enriched_data
WHERE STATE = 'UNLOCKED'
GROUP BY txn_day_of_week
ORDER BY txn_day_of_week;


-- ===============================================
-- Block 4.3: Early Unlocks by Vault Duration
-- Purpose:
--   Analyze how early unlock rates vary by the intended 
--   duration of a vault. Helps identify short-term misuse.
-- ===============================================

WITH lock_events AS (
  SELECT VAULT_ID, MIN(WHEN_ENTERED) AS lock_time
  FROM vault_transactions
  WHERE STATE = 'LOCKED'
  GROUP BY VAULT_ID
),

unlock_events AS (
  SELECT VAULT_ID, MIN(WHEN_ENTERED) AS unlock_time, 
         MIN(WHEN_SUPPOSED_TO_UNLOCK) AS intended_unlock_time
  FROM vault_transactions
  WHERE STATE = 'UNLOCKED'
  GROUP BY VAULT_ID
),

vault_lifecycle AS (
  SELECT 
    l.VAULT_ID,
    l.lock_time,
    u.unlock_time,
    u.intended_unlock_time,
    DATE_DIFF('day', l.lock_time, u.intended_unlock_time) AS vault_duration_days,
    CASE 
      WHEN u.unlock_time < u.intended_unlock_time THEN 1 ELSE 0 
    END AS is_early_unlock
  FROM lock_events l
  JOIN unlock_events u ON l.VAULT_ID = u.VAULT_ID
  WHERE l.lock_time IS NOT NULL AND u.unlock_time IS NOT NULL
),

bucketed AS (
  SELECT *,
    CASE 
      WHEN vault_duration_days < 7 THEN '< 7 days'
      WHEN vault_duration_days BETWEEN 7 AND 14 THEN '7–14 days'
      WHEN vault_duration_days BETWEEN 15 AND 30 THEN '15–30 days'
      ELSE '> 30 days'
    END AS duration_bucket
  FROM vault_lifecycle
)

SELECT 
  duration_bucket,
  COUNT(*) AS total_unlocks,
  COUNT(*) FILTER (WHERE is_early_unlock = 1) AS early_unlocks,
  ROUND(100.0 * COUNT(*) FILTER (WHERE is_early_unlock = 1) / COUNT(*), 2) AS pct_early_unlocks
FROM bucketed
GROUP BY duration_bucket
ORDER BY 
  CASE duration_bucket
    WHEN '< 7 days' THEN 1
    WHEN '7–14 days' THEN 2
    WHEN '15–30 days' THEN 3
    WHEN '> 30 days' THEN 4
  END;


  --------------------------------------------------------------------------------------------------------------------------------------------------------------------------

-- ===============================================
-- Block 5.1: IVR Launch Impact Analysis
-- Purpose:
--   Compare behavior before and after IVR introduction on Dec 4, 2024.
--   Measures: % early unlocks, % support unlocks, IVR adoption.
-- ===============================================

WITH raw_data AS (
  SELECT *,
         DATE_TRUNC('day', WHEN_ENTERED) AS event_day
  FROM vault_transactions
  WHERE WHEN_ENTERED IS NOT NULL
    AND TRANSACTION_ID > 0
    AND NOT LOWER(LOCK_UNLOCK_INITIATOR) LIKE '%test%'
),

enriched_data AS (
  SELECT *,
         -- Clean channel bucketing based on raw values
         CASE
           WHEN LOCK_UNLOCK_INITIATOR = 'SUPPORT' THEN 'SUPPORT'
           WHEN LOCK_UNLOCK_INITIATOR = 'INTERACTIVE_VOICE_RESPONSE' THEN 'IVR'
           WHEN LOCK_UNLOCK_INITIATOR = 'CUSTOMER' THEN 'USER'
           WHEN LOCK_UNLOCK_INITIATOR = 'CHATBOT' THEN 'CHATBOT'
           ELSE 'OTHER'
         END AS unlock_channel,

         -- Early unlock flag
         CASE 
           WHEN STATE = 'UNLOCKED'
             AND WHEN_SUPPOSED_TO_UNLOCK IS NOT NULL
             AND WHEN_ENTERED < WHEN_SUPPOSED_TO_UNLOCK
           THEN 1 ELSE 0
         END AS is_early_unlock,

         -- Tag IVR launch period
         CASE 
           WHEN WHEN_ENTERED < DATE '2024-12-04' THEN 'PRE_IVR'
           ELSE 'POST_IVR'
         END AS ivr_period

  FROM raw_data
)

-- Final aggregation
SELECT 
  ivr_period,
  COUNT(*) AS total_unlocks,

  -- Channel-level counts
  COUNT(*) FILTER (WHERE unlock_channel = 'SUPPORT') AS support_unlocks,
  COUNT(*) FILTER (WHERE unlock_channel = 'IVR') AS ivr_unlocks,

  -- Behavior flag
  COUNT(*) FILTER (WHERE is_early_unlock = 1) AS early_unlocks,

  -- Share metrics
  ROUND(100.0 * COUNT(*) FILTER (WHERE unlock_channel = 'SUPPORT') / COUNT(*), 2) AS pct_support_unlocks,
  ROUND(100.0 * COUNT(*) FILTER (WHERE unlock_channel = 'IVR') / COUNT(*), 2) AS pct_ivr_unlocks,
  ROUND(100.0 * COUNT(*) FILTER (WHERE is_early_unlock = 1) / COUNT(*), 2) AS pct_early_unlocks

FROM enriched_data
WHERE STATE = 'UNLOCKED'
GROUP BY ivr_period
ORDER BY ivr_period;

-- ===============================================
-- Block 5.2: IVR Adoption Over Time
-- Purpose:
--   Plot IVR unlock share week by week post-launch.
--   Proves adoption and behavior change trajectory.
-- ===============================================

WITH raw_data AS (
  SELECT *,
         DATE_TRUNC('week', WHEN_ENTERED) AS week_start
  FROM vault_transactions
  WHERE WHEN_ENTERED IS NOT NULL
    AND TRANSACTION_ID > 0
    AND NOT LOWER(LOCK_UNLOCK_INITIATOR) LIKE '%test%'
),

enriched_data AS (
  SELECT *,
         CASE
           WHEN LOCK_UNLOCK_INITIATOR = 'SUPPORT' THEN 'SUPPORT'
           WHEN LOCK_UNLOCK_INITIATOR = 'INTERACTIVE_VOICE_RESPONSE' THEN 'IVR'
           WHEN LOCK_UNLOCK_INITIATOR = 'CUSTOMER' THEN 'USER'
           WHEN LOCK_UNLOCK_INITIATOR = 'CHATBOT' THEN 'CHATBOT'
           ELSE 'OTHER'
         END AS unlock_channel
  FROM raw_data
)

SELECT 
  week_start,
  COUNT(*) AS total_unlocks,
  COUNT(*) FILTER (WHERE unlock_channel = 'IVR') AS ivr_unlocks,
  ROUND(100.0 * COUNT(*) FILTER (WHERE unlock_channel = 'IVR') / COUNT(*), 2) AS pct_ivr_unlocks
FROM enriched_data
WHERE STATE = 'UNLOCKED'
  AND WHEN_ENTERED >= DATE '2024-12-01'  -- IVR rollout window
GROUP BY week_start
ORDER BY week_start;

-- ===============================================
-- Block 5.3: Weekly Support Unlock Volume
-- Purpose:
--   Track SUPPORT unlock volume over time.
--   Visual proof of IVR impact on operational load.
-- ===============================================

WITH raw_data AS (
  SELECT *,
         DATE_TRUNC('week', WHEN_ENTERED) AS week_start
  FROM vault_transactions
  WHERE WHEN_ENTERED IS NOT NULL
    AND TRANSACTION_ID > 0
    AND NOT LOWER(LOCK_UNLOCK_INITIATOR) LIKE '%test%'
),

enriched_data AS (
  SELECT *,
         CASE
           WHEN LOCK_UNLOCK_INITIATOR = 'SUPPORT' THEN 'SUPPORT'
           WHEN LOCK_UNLOCK_INITIATOR = 'INTERACTIVE_VOICE_RESPONSE' THEN 'IVR'
           WHEN LOCK_UNLOCK_INITIATOR = 'CUSTOMER' THEN 'USER'
           WHEN LOCK_UNLOCK_INITIATOR = 'CHATBOT' THEN 'CHATBOT'
           ELSE 'OTHER'
         END AS unlock_channel
  FROM raw_data
)

SELECT 
  week_start,
  COUNT(*) FILTER (WHERE unlock_channel = 'SUPPORT') AS support_unlocks
FROM enriched_data
WHERE STATE = 'UNLOCKED'
  AND week_start >= DATE '2024-11-01' -- buffer before IVR launch
GROUP BY week_start
ORDER BY week_start;

-- ===============================================
-- Block 6.1: SUPPORT Unlocks by Day of Week and Hour
-- Purpose:
--   Identify peak support demand hours for staffing alignment.
-- ===============================================

WITH raw_data AS (
  SELECT *,
         EXTRACT(dow FROM WHEN_ENTERED) AS txn_day_of_week,  -- 0 = Sunday
         EXTRACT(hour FROM WHEN_ENTERED) AS txn_hour
  FROM vault_transactions
  WHERE WHEN_ENTERED IS NOT NULL
    AND TRANSACTION_ID > 0
    AND NOT LOWER(LOCK_UNLOCK_INITIATOR) LIKE '%test%'
),

enriched_data AS (
  SELECT *,
         CASE
           WHEN LOCK_UNLOCK_INITIATOR = 'SUPPORT' THEN 'SUPPORT'
           WHEN LOCK_UNLOCK_INITIATOR = 'INTERACTIVE_VOICE_RESPONSE' THEN 'IVR'
           WHEN LOCK_UNLOCK_INITIATOR = 'CUSTOMER' THEN 'USER'
           WHEN LOCK_UNLOCK_INITIATOR = 'CHATBOT' THEN 'CHATBOT'
           ELSE 'OTHER'
         END AS unlock_channel
  FROM raw_data
)

SELECT 
  txn_day_of_week,  -- 0 = Sunday, 1 = Monday, ...
  txn_hour,
  COUNT(*) FILTER (WHERE unlock_channel = 'SUPPORT') AS support_unlocks
FROM enriched_data
WHERE STATE = 'UNLOCKED'
GROUP BY txn_day_of_week, txn_hour
ORDER BY txn_day_of_week, txn_hour;

-- ===============================================
-- Block 6.2: Estimate Support Agents Needed per Hour
-- Purpose:
--   Convert SUPPORT unlock volume into staffing needs using AHT.
-- ===============================================

WITH raw_data AS (
  SELECT *,
         EXTRACT(dow FROM WHEN_ENTERED) AS txn_day_of_week,  -- 0 = Sunday
         EXTRACT(hour FROM WHEN_ENTERED) AS txn_hour
  FROM vault_transactions
  WHERE WHEN_ENTERED IS NOT NULL
    AND TRANSACTION_ID > 0
    AND NOT LOWER(LOCK_UNLOCK_INITIATOR) LIKE '%test%'
),

enriched_data AS (
  SELECT *,
         CASE
           WHEN LOCK_UNLOCK_INITIATOR = 'SUPPORT' THEN 'SUPPORT'
           WHEN LOCK_UNLOCK_INITIATOR = 'INTERACTIVE_VOICE_RESPONSE' THEN 'IVR'
           WHEN LOCK_UNLOCK_INITIATOR = 'CUSTOMER' THEN 'USER'
           WHEN LOCK_UNLOCK_INITIATOR = 'CHATBOT' THEN 'CHATBOT'
           ELSE 'OTHER'
         END AS unlock_channel
  FROM raw_data
)

SELECT 
  txn_day_of_week,
  txn_hour,
  COUNT(*) FILTER (WHERE unlock_channel = 'SUPPORT') AS support_unlocks,
  
  -- Estimate required agents assuming 8 mins AHT (7.5 unlocks/hour/agent)
  ROUND(COUNT(*) FILTER (WHERE unlock_channel = 'SUPPORT') / 7.5, 1) AS required_agents

FROM enriched_data
WHERE STATE = 'UNLOCKED'
GROUP BY txn_day_of_week, txn_hour
ORDER BY support_unlocks DESC;

-- ===============================================
-- Final SELECT: Summary KPI Snapshot (Q1–Q3)
-- Purpose:
--   Surface key behavioral and operational insights for report.
--   One row per insight. Pulls from prior logic without recomputing.
-- ===============================================
SELECT '1. Early Unlock Rate (PRE_IVR)' AS metric,
       ROUND(100.0 * COUNT(*) FILTER (
           WHERE STATE = 'UNLOCKED'
             AND WHEN_SUPPOSED_TO_UNLOCK IS NOT NULL
             AND WHEN_ENTERED < WHEN_SUPPOSED_TO_UNLOCK
             AND WHEN_ENTERED < DATE '2024-12-04'
       ) / COUNT(*) FILTER (
           WHERE STATE = 'UNLOCKED' AND WHEN_ENTERED < DATE '2024-12-04'
       ), 2) AS value
FROM vault_transactions

UNION ALL

SELECT '2. Early Unlock Rate (POST_IVR)',
       ROUND(100.0 * COUNT(*) FILTER (
           WHERE STATE = 'UNLOCKED'
             AND WHEN_SUPPOSED_TO_UNLOCK IS NOT NULL
             AND WHEN_ENTERED < WHEN_SUPPOSED_TO_UNLOCK
             AND WHEN_ENTERED >= DATE '2024-12-04'
       ) / COUNT(*) FILTER (
           WHERE STATE = 'UNLOCKED' AND WHEN_ENTERED >= DATE '2024-12-04'
       ), 2)
FROM vault_transactions

UNION ALL

SELECT '3. IVR Unlock Share (POST_IVR)',
       ROUND(100.0 * COUNT(*) FILTER (
           WHERE STATE = 'UNLOCKED'
             AND LOCK_UNLOCK_INITIATOR = 'INTERACTIVE_VOICE_RESPONSE'
             AND WHEN_ENTERED >= DATE '2024-12-04'
       ) / COUNT(*) FILTER (
           WHERE STATE = 'UNLOCKED' AND WHEN_ENTERED >= DATE '2024-12-04'
       ), 2)
FROM vault_transactions

UNION ALL

SELECT '4. SUPPORT Unlock Share (PRE_IVR)',
       ROUND(100.0 * COUNT(*) FILTER (
           WHERE STATE = 'UNLOCKED'
             AND LOCK_UNLOCK_INITIATOR = 'SUPPORT'
             AND WHEN_ENTERED < DATE '2024-12-04'
       ) / COUNT(*) FILTER (
           WHERE STATE = 'UNLOCKED' AND WHEN_ENTERED < DATE '2024-12-04'
       ), 2)
FROM vault_transactions

UNION ALL

SELECT '5. SUPPORT Unlock Share (POST_IVR)',
       ROUND(100.0 * COUNT(*) FILTER (
           WHERE STATE = 'UNLOCKED'
             AND LOCK_UNLOCK_INITIATOR = 'SUPPORT'
             AND WHEN_ENTERED >= DATE '2024-12-04'
       ) / COUNT(*) FILTER (
           WHERE STATE = 'UNLOCKED' AND WHEN_ENTERED >= DATE '2024-12-04'
       ), 2)
FROM vault_transactions

UNION ALL

SELECT '6. Early Unlock Rate for Vaults < 7 Days',
       ROUND(100.0 * COUNT(*) FILTER (
           WHERE STATE = 'UNLOCKED'
             AND WHEN_SUPPOSED_TO_UNLOCK IS NOT NULL
             AND VAULT_ID IN (
                 SELECT l.VAULT_ID
                 FROM (
                     SELECT VAULT_ID,
                            MIN(WHEN_ENTERED) FILTER (WHERE STATE = 'LOCKED') AS lock_time,
                            MIN(WHEN_SUPPOSED_TO_UNLOCK) FILTER (WHERE STATE = 'UNLOCKED') AS intended_unlock_time
                     FROM vault_transactions
                     GROUP BY VAULT_ID
                 ) l
                 WHERE DATE_DIFF('day', lock_time, intended_unlock_time) < 7
             )
             AND WHEN_ENTERED < WHEN_SUPPOSED_TO_UNLOCK
       ) / COUNT(*) FILTER (
           WHERE STATE = 'UNLOCKED'
             AND VAULT_ID IN (
                 SELECT l.VAULT_ID
                 FROM (
                     SELECT VAULT_ID,
                            MIN(WHEN_ENTERED) FILTER (WHERE STATE = 'LOCKED') AS lock_time,
                            MIN(WHEN_SUPPOSED_TO_UNLOCK) FILTER (WHERE STATE = 'UNLOCKED') AS intended_unlock_time
                     FROM vault_transactions
                     GROUP BY VAULT_ID
                 ) l
                 WHERE DATE_DIFF('day', lock_time, intended_unlock_time) < 7
             )
       ), 2)
FROM vault_transactions

UNION ALL

SELECT '7. Peak Support Hour (UTC)',
       CAST(txn_hour AS VARCHAR) || ':00 on weekday ' || CAST(txn_day_of_week AS VARCHAR)
FROM (
    SELECT 
      EXTRACT(dow FROM WHEN_ENTERED) AS txn_day_of_week,
      EXTRACT(hour FROM WHEN_ENTERED) AS txn_hour,
      COUNT(*) AS support_calls
    FROM vault_transactions
    WHERE STATE = 'UNLOCKED'
      AND LOCK_UNLOCK_INITIATOR = 'SUPPORT'
    GROUP BY txn_day_of_week, txn_hour
    ORDER BY support_calls DESC
    LIMIT 1
) AS peak;


-- ===============================================
-- End of wave_vault_analysis.sql
-- ===============================================
