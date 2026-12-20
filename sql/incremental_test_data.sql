-- Simulate 100 new guest records
INSERT INTO staging.incoming_data (
    source_name,
    record_id,
    raw_data
)
SELECT
    'guests',
    'GST' || LPAD(i::TEXT, 6, '0'),
    jsonb_build_object(
        'guest_id', 'GST' || LPAD(i::TEXT, 6, '0'),
        'guest_name', 'New Guest ' || i,
        'email', 'guest' || i || '@example.com',
        'phone', '90000' || i::TEXT,
        'city', 'Guwahati',
        'country', 'India'
    )
FROM generate_series(50001, 50100) AS i
WHERE NOT EXISTS (
    SELECT 1
    FROM staging.incoming_data
    WHERE source_name = 'guests'
    AND record_id = 'GST' || LPAD(i::TEXT, 6, '0')
);
-- Simulate 100 new hotel bookings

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
        'guest_id',
        'GST' || LPAD((i - 100100)::TEXT, 6, '0'),
        'room_type', 'Deluxe',
        'booking_date', '2026-02-01',
        'currency', 'INR',
        'room_rate', 5000,
        'status', 'Confirmed'
    )
FROM generate_series(150101, 150200) AS i
WHERE NOT EXISTS (
    SELECT 1
    FROM staging.incoming_data
    WHERE source_name = 'bookings'
    AND record_id = 'BKG' || i::TEXT
);
-- Simulate 14 new room inventory records

INSERT INTO staging.incoming_data (
    source_name,
    record_id,
    raw_data
)
SELECT
    'inventory',
    'HTL' || LPAD(i::TEXT, 3, '0')
        || '_2026-02-01_Deluxe',
    jsonb_build_object(
        'property_id',
        'HTL' || LPAD(i::TEXT, 3, '0'),
        'inventory_date', '2026-02-01',
        'room_type', 'Deluxe',
        'total_rooms', 30,
        'occupied_rooms', 20,
        'available_rooms', 10
    )
FROM generate_series(1, 14) AS i
WHERE NOT EXISTS (
    SELECT 1
    FROM staging.incoming_data
    WHERE source_name = 'inventory'
    AND record_id = 'HTL' || LPAD(i::TEXT, 3, '0')
        || '_2026-02-01_Deluxe'
);
-- ==========================================
-- 4. GENERATE 100 NEW GUEST STAYS
-- ==========================================

INSERT INTO staging.incoming_data (
    source_name,
    record_id,
    raw_data
)
SELECT
    'stays',
    'STY' || i::TEXT,
    jsonb_build_object(
        'stay_id', 'STY' || i::TEXT,
        'booking_id', 'BKG' || (i + 25100)::TEXT,
        'guest_id',
        'GST' || LPAD((i - 75000)::TEXT, 6, '0'),
        'property_id', 'HTL001',
        'room_type', 'Deluxe',
        'booking_date', '2026-02-01',
        'check_in',
        DATE '2026-02-02' + ((i - 125001) % 20),
        'check_out',
        DATE '2026-02-04' + ((i - 125001) % 20),
        'stay_duration', 2
    )
FROM generate_series(125001, 125100) AS i
WHERE NOT EXISTS (
    SELECT 1
    FROM staging.incoming_data
    WHERE source_name = 'stays'
    AND record_id = 'STY' || i::TEXT
);

-- ==========================================
-- 5. GENERATE 100 NEW CUSTOMER REVIEWS
-- ==========================================

INSERT INTO staging.incoming_data (
    source_name,
    record_id,
    raw_data
)
SELECT
    'reviews',
    'REV' || i::TEXT,
    jsonb_build_object(
        'review_id', 'REV' || i::TEXT,
        'stay_id', 'STY' || (i + 20954)::TEXT,
        'guest_id',
        'GST' || LPAD((i - 54046)::TEXT, 6, '0'),
        'property_id', 'HTL001',
        'review_date',
        DATE '2026-02-05' + ((i - 104047) % 20),
        'rating', 4 + (i % 2),
        'review_text', 'Good service and hospitality'
    )
FROM generate_series(104047, 104146) AS i
WHERE NOT EXISTS (
    SELECT 1
    FROM staging.incoming_data
    WHERE source_name = 'reviews'
    AND record_id = 'REV' || i::TEXT
);

-- ==========================================
-- 6. SIMULATE UPDATES TO 14 EXISTING HOTELS
-- ==========================================

INSERT INTO staging.incoming_data (
    source_name,
    record_id,
    raw_data
)
SELECT
    'properties',
    p.property_id,
    jsonb_build_object(
        'property_id', p.property_id,
        'property_name', p.property_name,
        'city', p.city,
        'state', p.state,
        'total_rooms', p.total_rooms + 5,
        'star_rating', p.star_rating
    )
FROM warehouse.dim_property p
WHERE NOT EXISTS (
    SELECT 1
    FROM staging.incoming_data i
    WHERE i.source_name = 'properties'
    AND i.record_id = p.property_id
);

-- ==========================================
-- VERIFY ALL PENDING INCREMENTAL RECORDS
-- ==========================================

SELECT
    COALESCE(source_name, 'TOTAL') AS dataset,
    COUNT(*) AS pending_records
FROM staging.pending_records
GROUP BY ROLLUP(source_name)
ORDER BY source_name;