-- DAILY RECONCILIATION AND DATA QUALITY MONITORING

BEGIN;

-- ==========================================
-- 1. PREPARE CURRENT SOURCE RECORDS
-- ==========================================

CREATE TEMP TABLE current_source
ON COMMIT DROP AS

SELECT DISTINCT ON (source_name, record_id)
    source_name,
    record_id,
    raw_data
FROM (
    SELECT
        source_name,
        source_record_id AS record_id,
        raw_data,
        0 AS priority,
        staging_id AS sequence_id
    FROM staging.raw_records
    WHERE batch_id = 'INITIAL_LOAD_001'

    UNION ALL

    SELECT
        source_name,
        record_id,
        raw_data,
        1 AS priority,
        event_id AS sequence_id
    FROM staging.incoming_data
) combined

ORDER BY source_name, record_id,
         priority DESC, sequence_id DESC;

-- ==========================================
-- 2. PREPARE DAILY SOURCE COUNTS
-- ==========================================

CREATE TEMP TABLE daily_source
ON COMMIT DROP AS

SELECT
    source_name,
    CASE source_name
        WHEN 'bookings'
        THEN (raw_data->>'booking_date')::DATE

        WHEN 'inventory'
        THEN (raw_data->>'inventory_date')::DATE

        WHEN 'stays'
        THEN (raw_data->>'check_in')::DATE

        WHEN 'reviews'
        THEN (raw_data->>'review_date')::DATE
    END AS business_date,

    COUNT(*) AS source_total

FROM current_source

WHERE source_name IN (
    'bookings',
    'inventory',
    'stays',
    'reviews'
)

GROUP BY 1, 2;

-- ==========================================
-- 3. PREPARE DAILY WAREHOUSE COUNTS
-- ==========================================

CREATE TEMP TABLE daily_warehouse
ON COMMIT DROP AS

SELECT
    'bookings' AS source_name,
    booking_date AS business_date,
    COUNT(*) AS warehouse_total
FROM warehouse.fact_booking
GROUP BY booking_date

UNION ALL

SELECT
    'inventory',
    inventory_date,
    COUNT(*)
FROM warehouse.fact_inventory
GROUP BY inventory_date

UNION ALL

SELECT
    'stays',
    check_in,
    COUNT(*)
FROM warehouse.fact_stay
GROUP BY check_in

UNION ALL

SELECT
    'reviews',
    review_date,
    COUNT(*)
FROM warehouse.fact_review
GROUP BY review_date;

-- ==========================================
-- 4. STORE DAILY RECONCILIATION RESULTS
-- ==========================================

DELETE FROM monitoring.reconciliation
WHERE batch_id = 'DAILY_CHECK_001';

INSERT INTO monitoring.reconciliation (
    batch_id,
    reconciliation_date,
    table_name,
    metric_name,
    source_total,
    warehouse_total,
    difference_percentage,
    status
)

SELECT
    'DAILY_CHECK_001',
    COALESCE(s.business_date, w.business_date),
    COALESCE(s.source_name, w.source_name),
    'ROW_COUNT',
    COALESCE(s.source_total, 0),
    COALESCE(w.warehouse_total, 0),

    CASE
        WHEN COALESCE(s.source_total, 0) = 0
        THEN 100
        ELSE ROUND(
            ABS(s.source_total
            - COALESCE(w.warehouse_total, 0))
            * 100.0 / s.source_total, 6
        )
    END,

    CASE
        WHEN COALESCE(s.source_total, 0) > 0
        AND ABS(
            s.source_total
            - COALESCE(w.warehouse_total, 0)
        ) * 100.0 / s.source_total < 0.1
        THEN 'PASS'
        ELSE 'FAIL'
    END

FROM daily_source s

FULL OUTER JOIN daily_warehouse w
ON s.source_name = w.source_name
AND s.business_date = w.business_date;

-- ==========================================
-- 5. AUTOMATED DATA QUALITY CHECKS
-- ==========================================

DELETE FROM monitoring.data_quality
WHERE batch_id = 'DAILY_CHECK_001';

INSERT INTO monitoring.data_quality (
    batch_id,
    table_name,
    check_name,
    total_records,
    failed_records,
    status
)

SELECT
    'DAILY_CHECK_001',
    table_name,
    check_name,
    total_records,
    failed_records,

    CASE
        WHEN failed_records = 0 THEN 'PASS'
        ELSE 'FAIL'
    END

FROM (

    -- Duplicate bookings
    SELECT
        'fact_booking' AS table_name,
        'Duplicate bookings' AS check_name,
        COUNT(*) AS total_records,
        COUNT(*) - COUNT(DISTINCT booking_id)
        AS failed_records
    FROM warehouse.fact_booking

    UNION ALL

    -- Duplicate guest stays
    SELECT
        'fact_stay',
        'Duplicate stays',
        COUNT(*),
        COUNT(*) - COUNT(DISTINCT stay_id)
    FROM warehouse.fact_stay

    UNION ALL

    -- Duplicate reviews
    SELECT
        'fact_review',
        'Duplicate reviews',
        COUNT(*),
        COUNT(*) - COUNT(DISTINCT review_id)
    FROM warehouse.fact_review

    UNION ALL

    -- Duplicate inventory
    SELECT
        'fact_inventory',
        'Duplicate inventory',
        COUNT(*),
        COUNT(*) - COUNT(DISTINCT (
            property_id,
            room_id,
            inventory_date
        ))
    FROM warehouse.fact_inventory

    UNION ALL

    -- Invalid booking prices
    SELECT
        'fact_booking',
        'Invalid room rates',
        COUNT(*),
        COUNT(*) FILTER (
            WHERE room_rate <= 0
            OR room_rate_inr <= 0
        )
    FROM warehouse.fact_booking

    UNION ALL

    -- Missing booking keys
    SELECT
        'fact_booking',
        'Missing booking keys',
        COUNT(*),
        COUNT(*) FILTER (
            WHERE booking_id IS NULL
            OR guest_id IS NULL
            OR property_id IS NULL
            OR room_id IS NULL
        )
    FROM warehouse.fact_booking

    UNION ALL

    -- Invalid customer ratings
    SELECT
        'fact_review',
        'Invalid ratings',
        COUNT(*),
        COUNT(*) FILTER (
            WHERE rating NOT BETWEEN 1 AND 5
        )
    FROM warehouse.fact_review

    UNION ALL

    -- Invalid inventory
    SELECT
        'fact_inventory',
        'Inventory consistency',
        COUNT(*),
        COUNT(*) FILTER (
            WHERE occupied_rooms
            + available_rooms <> total_rooms
            OR occupied_rooms < 0
            OR available_rooms < 0
        )
    FROM warehouse.fact_inventory

    UNION ALL

    -- Invalid stay dates
    SELECT
        'fact_stay',
        'Invalid stay dates',
        COUNT(*),
        COUNT(*) FILTER (
            WHERE check_out <= check_in
        )
    FROM warehouse.fact_stay

    UNION ALL

    -- Referential integrity
    SELECT
        'fact_stay',
        'Missing parent bookings',
        COUNT(*),
        COUNT(*) FILTER (
            WHERE b.booking_id IS NULL
        )
    FROM warehouse.fact_stay s
    LEFT JOIN warehouse.fact_booking b
    ON s.booking_id = b.booking_id

    UNION ALL

    SELECT
        'fact_review',
        'Missing parent stays',
        COUNT(*),
        COUNT(*) FILTER (
            WHERE s.stay_id IS NULL
        )
    FROM warehouse.fact_review r
    LEFT JOIN warehouse.fact_stay s
    ON r.stay_id = s.stay_id

) quality_results;

-- ==========================================
-- 6. DISPLAY DATA QUALITY REPORT
-- ==========================================

SELECT
    check_name,
    total_records,
    failed_records,
    status
FROM monitoring.data_quality
WHERE batch_id = 'DAILY_CHECK_001'
ORDER BY check_name;

-- ==========================================
-- 7. DISPLAY RECONCILIATION SUMMARY
-- ==========================================

SELECT
    table_name,
    COUNT(*) AS days_checked,
    COUNT(*) FILTER (
        WHERE status = 'PASS'
    ) AS passed_days,
    COUNT(*) FILTER (
        WHERE status = 'FAIL'
    ) AS failed_days,
    ROUND(
        MAX(difference_percentage), 4
    ) AS max_difference_pct

FROM monitoring.reconciliation
WHERE batch_id = 'DAILY_CHECK_001'
GROUP BY table_name
ORDER BY table_name;

COMMIT;