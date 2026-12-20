-- QUARANTINE-ADJUSTED DAILY RECONCILIATION

BEGIN;

DELETE FROM monitoring.reconciliation
WHERE batch_id = 'ADJUSTED_CHECK_001';

WITH quarantine_daily AS (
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

        COUNT(DISTINCT record_id) AS rejected_records

    FROM monitoring.quarantine

    WHERE source_name IN (
        'bookings',
        'inventory',
        'stays',
        'reviews'
    )
    AND batch_id = 'INITIAL_LOAD_001'

    GROUP BY 1, 2
),

adjusted AS (
    SELECT
        r.table_name,
        r.reconciliation_date,
        r.source_total
        - COALESCE(q.rejected_records, 0)
        AS valid_source_total,
        r.warehouse_total

    FROM monitoring.reconciliation r

    LEFT JOIN quarantine_daily q
    ON r.table_name = q.source_name
    AND r.reconciliation_date = q.business_date

    WHERE r.batch_id = 'DAILY_CHECK_001'
)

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
    'ADJUSTED_CHECK_001',
    reconciliation_date,
    table_name,
    'VALID_SOURCE_ROW_COUNT',
    valid_source_total,
    warehouse_total,

    CASE
        WHEN valid_source_total = 0
        AND warehouse_total = 0 THEN 0

        WHEN valid_source_total <= 0 THEN 100

        ELSE ROUND(
            ABS(valid_source_total - warehouse_total)
            * 100.0 / valid_source_total, 6
        )
    END,

    CASE
        WHEN valid_source_total = warehouse_total
        THEN 'PASS'

        WHEN valid_source_total > 0
        AND ABS(valid_source_total - warehouse_total)
        * 100.0 / valid_source_total < 0.1
        THEN 'PASS'

        ELSE 'FAIL'
    END

FROM adjusted;

-- FINAL RECONCILIATION REPORT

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

WHERE batch_id = 'ADJUSTED_CHECK_001'

GROUP BY table_name
ORDER BY table_name;

COMMIT;