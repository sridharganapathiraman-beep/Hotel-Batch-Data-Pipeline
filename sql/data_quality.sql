-- DATA QUALITY AND QUARANTINE MANAGEMENT

BEGIN;

-- Remove previous results for these checks on rerun
DELETE FROM monitoring.quarantine
WHERE batch_id = 'INITIAL_LOAD_001'
AND reason_code IN (
    'DUPLICATE_GUEST',
    'MISSING_RATE',
    'INVALID_RATE',
    'INVALID_RATING'
);

-- 1. Identify duplicate guest records
WITH duplicate_guests AS (
    SELECT *,
        ROW_NUMBER() OVER (
            PARTITION BY source_record_id
            ORDER BY staging_id
        ) AS row_num
    FROM staging.raw_records
    WHERE source_name = 'guests'
    AND batch_id = 'INITIAL_LOAD_001'
)
INSERT INTO monitoring.quarantine
(batch_id, source_name, record_id,
 raw_data, reason_code, error_description)
SELECT
    batch_id,
    source_name,
    source_record_id,
    raw_data,
    'DUPLICATE_GUEST',
    'Duplicate guest profile detected'
FROM duplicate_guests
WHERE row_num > 1;

-- 2. Identify missing room rates
INSERT INTO monitoring.quarantine
(batch_id, source_name, record_id,
 raw_data, reason_code, error_description)
SELECT
    batch_id,
    source_name,
    source_record_id,
    raw_data,
    'MISSING_RATE',
    'Room rate is missing'
FROM staging.raw_records
WHERE source_name = 'bookings'
AND batch_id = 'INITIAL_LOAD_001'
AND NULLIF(TRIM(raw_data->>'room_rate'), '') IS NULL;

-- 3. Identify invalid room rates
INSERT INTO monitoring.quarantine
(batch_id, source_name, record_id,
 raw_data, reason_code, error_description)
SELECT
    batch_id,
    source_name,
    source_record_id,
    raw_data,
    'INVALID_RATE',
    'Room rate is zero or negative'
FROM staging.raw_records
WHERE source_name = 'bookings'
AND batch_id = 'INITIAL_LOAD_001'
AND NULLIF(TRIM(raw_data->>'room_rate'), '')::NUMERIC <= 0;

-- 4. Identify invalid customer ratings
INSERT INTO monitoring.quarantine
(batch_id, source_name, record_id,
 raw_data, reason_code, error_description)
SELECT
    batch_id,
    source_name,
    source_record_id,
    raw_data,
    'INVALID_RATING',
    'Customer rating outside valid range'
FROM staging.raw_records
WHERE source_name = 'reviews'
AND batch_id = 'INITIAL_LOAD_001'
AND (raw_data->>'rating')::INTEGER NOT BETWEEN 1 AND 5;

-- 5. Generate quality summary
SELECT
    COALESCE(reason_code, 'TOTAL') AS issue_type,
    COUNT(*) AS affected_records
FROM monitoring.quarantine
WHERE batch_id = 'INITIAL_LOAD_001'
GROUP BY ROLLUP(reason_code)
ORDER BY reason_code;

COMMIT;