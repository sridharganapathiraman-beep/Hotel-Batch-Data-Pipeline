-- HOTEL DATA WAREHOUSE FACT LOADING

BEGIN;

-- 1. LOAD BOOKING FACT TABLE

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
    s.raw_data->>'booking_id',
    p.property_id,
    g.guest_id,
    r.room_id,
    (s.raw_data->>'booking_date')::DATE,
    s.raw_data->>'currency',
    NULLIF(s.raw_data->>'room_rate','')::NUMERIC,
    ROUND(
        NULLIF(s.raw_data->>'room_rate','')::NUMERIC
        * e.conversion_rate, 2
    ),
    s.raw_data->>'status'
FROM staging.raw_records s

JOIN warehouse.dim_property p
ON p.property_id = s.raw_data->>'property_id'

JOIN warehouse.dim_guest g
ON g.guest_id = s.raw_data->>'guest_id'

JOIN warehouse.room_mapping m
ON m.raw_room_type = s.raw_data->>'room_type'

JOIN warehouse.dim_room r
ON r.room_type = m.standard_room_type

JOIN warehouse.exchange_rates e
ON e.currency = s.raw_data->>'currency'
AND e.rate_date = (s.raw_data->>'booking_date')::DATE

WHERE s.source_name = 'bookings'
AND s.batch_id = 'INITIAL_LOAD_001'
AND NULLIF(s.raw_data->>'room_rate','')::NUMERIC > 0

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

-- 2. LOAD ROOM INVENTORY FACT TABLE

INSERT INTO warehouse.fact_inventory (
    property_id,
    room_id,
    inventory_date,
    total_rooms,
    occupied_rooms,
    available_rooms
)
SELECT
    p.property_id,
    r.room_id,
    (s.raw_data->>'inventory_date')::DATE,
    (s.raw_data->>'total_rooms')::INTEGER,
    (s.raw_data->>'occupied_rooms')::INTEGER,
    (s.raw_data->>'available_rooms')::INTEGER
FROM staging.raw_records s

JOIN warehouse.dim_property p
ON p.property_id = s.raw_data->>'property_id'

JOIN warehouse.dim_room r
ON r.room_type = s.raw_data->>'room_type'

WHERE s.source_name = 'inventory'
AND s.batch_id = 'INITIAL_LOAD_001'

ON CONFLICT (property_id, room_id, inventory_date)
DO UPDATE SET
    total_rooms = EXCLUDED.total_rooms,
    occupied_rooms = EXCLUDED.occupied_rooms,
    available_rooms = EXCLUDED.available_rooms;

-- 3. QUARANTINE STAYS WITH REJECTED BOOKINGS

DELETE FROM monitoring.quarantine
WHERE batch_id = 'INITIAL_LOAD_001'
AND reason_code IN (
    'MISSING_BOOKING',
    'MISSING_STAY'
);

INSERT INTO monitoring.quarantine (
    batch_id,
    source_name,
    record_id,
    raw_data,
    reason_code,
    error_description
)
SELECT
    s.batch_id,
    s.source_name,
    s.source_record_id,
    s.raw_data,
    'MISSING_BOOKING',
    'Associated booking unavailable in warehouse'
FROM staging.raw_records s

LEFT JOIN warehouse.fact_booking b
ON b.booking_id = s.raw_data->>'booking_id'

WHERE s.source_name = 'stays'
AND s.batch_id = 'INITIAL_LOAD_001'
AND b.booking_id IS NULL;

-- 4. LOAD GUEST STAY FACT TABLE

INSERT INTO warehouse.fact_stay (
    stay_id,
    booking_id,
    property_id,
    guest_id,
    room_id,
    check_in,
    check_out,
    stay_duration
)
SELECT
    s.raw_data->>'stay_id',
    b.booking_id,
    b.property_id,
    b.guest_id,
    b.room_id,
    (s.raw_data->>'check_in')::DATE,
    (s.raw_data->>'check_out')::DATE,
    (s.raw_data->>'stay_duration')::INTEGER
FROM staging.raw_records s

JOIN warehouse.fact_booking b
ON b.booking_id = s.raw_data->>'booking_id'

WHERE s.source_name = 'stays'
AND s.batch_id = 'INITIAL_LOAD_001'

ON CONFLICT (stay_id)
DO UPDATE SET
    booking_id = EXCLUDED.booking_id,
    property_id = EXCLUDED.property_id,
    guest_id = EXCLUDED.guest_id,
    room_id = EXCLUDED.room_id,
    check_in = EXCLUDED.check_in,
    check_out = EXCLUDED.check_out,
    stay_duration = EXCLUDED.stay_duration;

-- 5. QUARANTINE REVIEWS WITH MISSING STAYS

INSERT INTO monitoring.quarantine (
    batch_id,
    source_name,
    record_id,
    raw_data,
    reason_code,
    error_description
)
SELECT
    s.batch_id,
    s.source_name,
    s.source_record_id,
    s.raw_data,
    'MISSING_STAY',
    'Associated guest stay unavailable in warehouse'
FROM staging.raw_records s

LEFT JOIN warehouse.fact_stay f
ON f.stay_id = s.raw_data->>'stay_id'

WHERE s.source_name = 'reviews'
AND s.batch_id = 'INITIAL_LOAD_001'
AND f.stay_id IS NULL
AND (s.raw_data->>'rating')::INTEGER BETWEEN 1 AND 5;

-- 6. LOAD CUSTOMER REVIEW FACT TABLE

INSERT INTO warehouse.fact_review (
    review_id,
    stay_id,
    guest_id,
    property_id,
    review_date,
    rating,
    review_text
)
SELECT
    s.raw_data->>'review_id',
    f.stay_id,
    f.guest_id,
    f.property_id,
    (s.raw_data->>'review_date')::DATE,
    (s.raw_data->>'rating')::INTEGER,
    s.raw_data->>'review_text'
FROM staging.raw_records s

JOIN warehouse.fact_stay f
ON f.stay_id = s.raw_data->>'stay_id'

WHERE s.source_name = 'reviews'
AND s.batch_id = 'INITIAL_LOAD_001'
AND (s.raw_data->>'rating')::INTEGER BETWEEN 1 AND 5

ON CONFLICT (review_id)
DO UPDATE SET
    stay_id = EXCLUDED.stay_id,
    guest_id = EXCLUDED.guest_id,
    property_id = EXCLUDED.property_id,
    review_date = EXCLUDED.review_date,
    rating = EXCLUDED.rating,
    review_text = EXCLUDED.review_text;

-- 7. VERIFY FACT TABLE RECORDS

SELECT 'Bookings' AS table_name,
COUNT(*) AS total_records
FROM warehouse.fact_booking

UNION ALL

SELECT 'Room Inventory', COUNT(*)
FROM warehouse.fact_inventory

UNION ALL

SELECT 'Guest Stays', COUNT(*)
FROM warehouse.fact_stay

UNION ALL

SELECT 'Customer Reviews', COUNT(*)
FROM warehouse.fact_review

UNION ALL

SELECT 'Quarantined Records', COUNT(*)
FROM monitoring.quarantine
WHERE batch_id = 'INITIAL_LOAD_001';

COMMIT;