-- DATA TRANSFORMATION AND DIMENSION LOADING

BEGIN;

-- 1. Load hotel properties
INSERT INTO warehouse.dim_property (
    property_id,
    property_name,
    city,
    state,
    total_rooms,
    star_rating
)
SELECT
    raw_data->>'property_id',
    TRIM(raw_data->>'property_name'),
    TRIM(raw_data->>'city'),
    TRIM(raw_data->>'state'),
    (raw_data->>'total_rooms')::INTEGER,
    (raw_data->>'star_rating')::INTEGER
FROM staging.raw_records
WHERE source_name = 'properties'
AND batch_id = 'INITIAL_LOAD_001'

ON CONFLICT (property_id)
DO UPDATE SET
    property_name = EXCLUDED.property_name,
    city = EXCLUDED.city,
    state = EXCLUDED.state,
    total_rooms = EXCLUDED.total_rooms,
    star_rating = EXCLUDED.star_rating;

-- 2. Remove duplicate guests and load unique records
INSERT INTO warehouse.dim_guest (
    guest_id,
    guest_name,
    email,
    phone,
    city,
    country
)
SELECT DISTINCT ON (source_record_id)
    raw_data->>'guest_id',
    TRIM(raw_data->>'guest_name'),
    LOWER(TRIM(raw_data->>'email')),
    raw_data->>'phone',
    TRIM(raw_data->>'city'),
    TRIM(raw_data->>'country')
FROM staging.raw_records
WHERE source_name = 'guests'
AND batch_id = 'INITIAL_LOAD_001'
ORDER BY source_record_id, staging_id

ON CONFLICT (guest_id)
DO UPDATE SET
    guest_name = EXCLUDED.guest_name,
    email = EXCLUDED.email,
    phone = EXCLUDED.phone,
    city = EXCLUDED.city,
    country = EXCLUDED.country;

-- 3. Prepare simulated currency exchange rates
INSERT INTO warehouse.exchange_rates (
    rate_date,
    currency,
    conversion_rate
)
SELECT
    date_id,
    'INR',
    1.00
FROM warehouse.dim_date
ON CONFLICT (rate_date, currency) DO NOTHING;

INSERT INTO warehouse.exchange_rates (
    rate_date,
    currency,
    conversion_rate
)
SELECT
    date_id,
    'USD',
    85.00
FROM warehouse.dim_date
ON CONFLICT (rate_date, currency) DO NOTHING;

-- 4. Verify dimension tables
SELECT 'Hotel Properties' AS table_name,
COUNT(*) AS total_records
FROM warehouse.dim_property

UNION ALL

SELECT 'Unique Guests', COUNT(*)
FROM warehouse.dim_guest

UNION ALL

SELECT 'Room Categories', COUNT(*)
FROM warehouse.dim_room

UNION ALL

SELECT 'Calendar Dates', COUNT(*)
FROM warehouse.dim_date

UNION ALL

SELECT 'Exchange Rates', COUNT(*)
FROM warehouse.exchange_rates;

COMMIT;