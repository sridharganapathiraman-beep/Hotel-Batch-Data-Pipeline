-- INCREMENTAL LOADING TEST

BEGIN;

-- Lock the booking watermark during processing
SELECT source_name
FROM monitoring.watermark
WHERE source_name = 'bookings'
FOR UPDATE;

-- Generate 100 simulated new bookings
INSERT INTO staging.incoming_data (
    source_name,
    record_id,
    raw_data
)
SELECT
    'bookings',
    'BKG' || i::TEXT,
    jsonb_build_object(
        'booking_id', 'BKG' || i::TEXT,
        'property_id', 'HTL001',
        'guest_id', 'GST000001',
        'room_type', 'Deluxe',
        'booking_date', '2026-01-15',
        'currency', 'INR',
        'room_rate', 4500,
        'status', 'Confirmed'
    )
FROM generate_series(150001, 150100) AS i
WHERE NOT EXISTS (
    SELECT 1
    FROM staging.incoming_data
    WHERE source_name = 'bookings'
    AND record_id = 'BKG' || i::TEXT
);

-- Capture pending booking records
CREATE TEMP TABLE booking_batch
ON COMMIT DROP AS
SELECT *
FROM staging.pending_records
WHERE source_name = 'bookings';

-- Verify pending records
SELECT COUNT(*) AS new_records_detected
FROM booking_batch;

-- Load new and updated bookings
INSERT INTO warehouse.fact_booking (
    booking_id,
    property_id,
    guest_id,
    room_id,
    booking_date,
    currency,
    room_rate,
    room_rate_inr,
    status
)
SELECT
    b.record_id,
    b.raw_data->>'property_id',
    b.raw_data->>'guest_id',
    r.room_id,
    (b.raw_data->>'booking_date')::DATE,
    b.raw_data->>'currency',
    (b.raw_data->>'room_rate')::NUMERIC,
    ROUND(
        (b.raw_data->>'room_rate')::NUMERIC
        * e.conversion_rate, 2
    ),
    b.raw_data->>'status'
FROM booking_batch b

LEFT JOIN warehouse.room_mapping m
ON m.raw_room_type = b.raw_data->>'room_type'

LEFT JOIN warehouse.dim_room r
ON r.room_type = m.standard_room_type

LEFT JOIN warehouse.exchange_rates e
ON e.currency = b.raw_data->>'currency'
AND e.rate_date = (b.raw_data->>'booking_date')::DATE

ON CONFLICT (booking_id)
DO UPDATE SET
    property_id = EXCLUDED.property_id,
    guest_id = EXCLUDED.guest_id,
    room_id = EXCLUDED.room_id,
    booking_date = EXCLUDED.booking_date,
    currency = EXCLUDED.currency,
    room_rate = EXCLUDED.room_rate,
    room_rate_inr = EXCLUDED.room_rate_inr,
    status = EXCLUDED.status;

-- Advance watermark after successful loading
UPDATE monitoring.watermark w
SET
    last_processed_timestamp = b.updated_at,
    last_record_id = b.event_id::TEXT,
    updated_at = CURRENT_TIMESTAMP
FROM (
    SELECT updated_at, event_id
    FROM booking_batch
    ORDER BY updated_at DESC, event_id DESC
    LIMIT 1
) b
WHERE w.source_name = 'bookings';

-- Verify total booking records
SELECT COUNT(*) AS total_bookings
FROM warehouse.fact_booking;

-- Verify duplicate bookings
SELECT
    COUNT(*) - COUNT(DISTINCT booking_id)
    AS duplicate_bookings
FROM warehouse.fact_booking;

-- Verify remaining pending records
SELECT COUNT(*) AS pending_records
FROM staging.pending_records
WHERE source_name = 'bookings';

COMMIT;