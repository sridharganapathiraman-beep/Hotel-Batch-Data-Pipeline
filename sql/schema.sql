-- Hotel Analytics Data Warehouse

CREATE SCHEMA IF NOT EXISTS warehouse;

-- Property Dimension
CREATE TABLE IF NOT EXISTS warehouse.dim_property (
    property_id VARCHAR(20) PRIMARY KEY,
    property_name VARCHAR(150) NOT NULL,
    city VARCHAR(100),
    state VARCHAR(100),
    total_rooms INTEGER CHECK (total_rooms > 0),
    star_rating INTEGER CHECK (star_rating BETWEEN 1 AND 5)
);

-- Guest Dimension
CREATE TABLE IF NOT EXISTS warehouse.dim_guest (
    guest_id VARCHAR(20) PRIMARY KEY,
    guest_name VARCHAR(150) NOT NULL,
    email VARCHAR(150),
    phone VARCHAR(30),
    city VARCHAR(100),
    country VARCHAR(100)
);

-- Room Dimension
CREATE TABLE IF NOT EXISTS warehouse.dim_room (
    room_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    room_type VARCHAR(50) UNIQUE NOT NULL
);

-- Date Dimension
CREATE TABLE IF NOT EXISTS warehouse.dim_date (
    date_id DATE PRIMARY KEY,
    day INTEGER NOT NULL,
    month INTEGER NOT NULL,
    year INTEGER NOT NULL,
    quarter INTEGER NOT NULL,
    day_name VARCHAR(15)
);
-- Booking Fact Table
CREATE TABLE IF NOT EXISTS warehouse.fact_booking (
    booking_id VARCHAR(20) PRIMARY KEY,
    property_id VARCHAR(20) NOT NULL
        REFERENCES warehouse.dim_property(property_id),
    guest_id VARCHAR(20) NOT NULL
        REFERENCES warehouse.dim_guest(guest_id),
    room_id INTEGER NOT NULL
        REFERENCES warehouse.dim_room(room_id),
    booking_date DATE NOT NULL
        REFERENCES warehouse.dim_date(date_id),
    currency VARCHAR(3) NOT NULL,
    room_rate NUMERIC(12,2) NOT NULL CHECK (room_rate > 0),
    room_rate_inr NUMERIC(12,2) NOT NULL CHECK (room_rate_inr > 0),
    status VARCHAR(30) NOT NULL
);

-- Room Inventory Fact Table
CREATE TABLE IF NOT EXISTS warehouse.fact_inventory (
    property_id VARCHAR(20)
        REFERENCES warehouse.dim_property(property_id),
    room_id INTEGER
        REFERENCES warehouse.dim_room(room_id),
    inventory_date DATE
        REFERENCES warehouse.dim_date(date_id),
    total_rooms INTEGER NOT NULL,
    occupied_rooms INTEGER NOT NULL,
    available_rooms INTEGER NOT NULL,
    PRIMARY KEY (property_id, room_id, inventory_date),
    CHECK (occupied_rooms >= 0 AND available_rooms >= 0),
    CHECK (occupied_rooms + available_rooms = total_rooms)
);

-- Guest Stay Fact Table
CREATE TABLE IF NOT EXISTS warehouse.fact_stay (
    stay_id VARCHAR(20) PRIMARY KEY,
    booking_id VARCHAR(20) NOT NULL
        REFERENCES warehouse.fact_booking(booking_id),
    property_id VARCHAR(20) NOT NULL
        REFERENCES warehouse.dim_property(property_id),
    guest_id VARCHAR(20) NOT NULL
        REFERENCES warehouse.dim_guest(guest_id),
    room_id INTEGER NOT NULL
        REFERENCES warehouse.dim_room(room_id),
    check_in DATE NOT NULL
        REFERENCES warehouse.dim_date(date_id),
    check_out DATE NOT NULL
        REFERENCES warehouse.dim_date(date_id),
    stay_duration INTEGER NOT NULL,
    CHECK (check_out > check_in),
    CHECK (stay_duration = check_out - check_in)
);

-- Customer Review Fact Table
CREATE TABLE IF NOT EXISTS warehouse.fact_review (
    review_id VARCHAR(20) PRIMARY KEY,
    stay_id VARCHAR(20) NOT NULL
        REFERENCES warehouse.fact_stay(stay_id),
    guest_id VARCHAR(20) NOT NULL
        REFERENCES warehouse.dim_guest(guest_id),
    property_id VARCHAR(20) NOT NULL
        REFERENCES warehouse.dim_property(property_id),
    review_date DATE NOT NULL
        REFERENCES warehouse.dim_date(date_id),
    rating INTEGER NOT NULL CHECK (rating BETWEEN 1 AND 5),
    review_text TEXT
);
-- ==========================================
-- STAGING AND MONITORING SCHEMAS
-- ==========================================

CREATE SCHEMA IF NOT EXISTS staging;
CREATE SCHEMA IF NOT EXISTS monitoring;

-- ==========================================
-- RAW DATA STAGING TABLE
-- ==========================================

CREATE TABLE IF NOT EXISTS staging.raw_records (
    staging_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    batch_id VARCHAR(100) NOT NULL,
    source_name VARCHAR(50) NOT NULL,
    source_record_id VARCHAR(100),
    source_updated_at TIMESTAMPTZ,
    raw_data JSONB NOT NULL,
    extracted_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ==========================================
-- QUARANTINE TABLE
-- ==========================================

CREATE TABLE IF NOT EXISTS monitoring.quarantine (
    quarantine_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    batch_id VARCHAR(100) NOT NULL,
    source_name VARCHAR(50) NOT NULL,
    record_id VARCHAR(100),
    raw_data JSONB NOT NULL,
    reason_code VARCHAR(100) NOT NULL,
    error_description TEXT,
    rejected_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ==========================================
-- INCREMENTAL LOAD WATERMARK TABLE
-- ==========================================

CREATE TABLE IF NOT EXISTS monitoring.watermark (
    source_name VARCHAR(50) PRIMARY KEY,
    last_processed_timestamp TIMESTAMPTZ NOT NULL,
    last_record_id VARCHAR(100),
    updated_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ==========================================
-- PIPELINE EXECUTION LOGS
-- ==========================================

CREATE TABLE IF NOT EXISTS monitoring.pipeline_logs (
    run_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    batch_id VARCHAR(100) NOT NULL,
    pipeline_name VARCHAR(100) NOT NULL,
    execution_date DATE NOT NULL,
    start_time TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    end_time TIMESTAMPTZ,
    records_extracted BIGINT DEFAULT 0,
    records_loaded BIGINT DEFAULT 0,
    records_rejected BIGINT DEFAULT 0,
    status VARCHAR(30) NOT NULL,
    error_message TEXT
);

-- ==========================================
-- DATA QUALITY REPORT
-- ==========================================

CREATE TABLE IF NOT EXISTS monitoring.data_quality (
    check_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    batch_id VARCHAR(100) NOT NULL,
    table_name VARCHAR(100) NOT NULL,
    check_name VARCHAR(100) NOT NULL,
    total_records BIGINT NOT NULL,
    failed_records BIGINT NOT NULL,
    status VARCHAR(20) NOT NULL,
    checked_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ==========================================
-- DAILY RECONCILIATION TABLE
-- ==========================================

CREATE TABLE IF NOT EXISTS monitoring.reconciliation (
    reconciliation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    batch_id VARCHAR(100) NOT NULL,
    reconciliation_date DATE NOT NULL,
    table_name VARCHAR(100) NOT NULL,
    metric_name VARCHAR(50) NOT NULL,
    source_total NUMERIC(20,2) NOT NULL,
    warehouse_total NUMERIC(20,2) NOT NULL,
    difference_percentage NUMERIC(12,6),
    status VARCHAR(20) NOT NULL,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- ==========================================
-- FAILURE NOTIFICATION LOGS
-- ==========================================

CREATE TABLE IF NOT EXISTS monitoring.alerts (
    alert_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    batch_id VARCHAR(100) NOT NULL,
    alert_type VARCHAR(100) NOT NULL,
    alert_message TEXT NOT NULL,
    delivery_status VARCHAR(30) DEFAULT 'PENDING',
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    sent_at TIMESTAMPTZ
);

-- ==========================================
-- CURRENCY EXCHANGE RATES
-- ==========================================

CREATE TABLE IF NOT EXISTS warehouse.exchange_rates (
    rate_date DATE NOT NULL,
    currency VARCHAR(3) NOT NULL,
    conversion_rate NUMERIC(12,6) NOT NULL,
    PRIMARY KEY (rate_date, currency),
    CHECK (conversion_rate > 0)
);

-- ==========================================
-- ROOM TYPE STANDARDIZATION
-- ==========================================

INSERT INTO warehouse.dim_room (room_type)
VALUES
    ('Standard'),
    ('Deluxe'),
    ('Premium'),
    ('Suite')
ON CONFLICT (room_type) DO NOTHING;

CREATE TABLE IF NOT EXISTS warehouse.room_mapping (
    raw_room_type VARCHAR(100) PRIMARY KEY,
    standard_room_type VARCHAR(50) NOT NULL
        REFERENCES warehouse.dim_room(room_type)
);

INSERT INTO warehouse.room_mapping
    (raw_room_type, standard_room_type)
VALUES
    ('Standard', 'Standard'),
    ('STD', 'Standard'),
    ('Deluxe', 'Deluxe'),
    ('DLX', 'Deluxe'),
    ('Deluxe Room', 'Deluxe'),
    ('Premium', 'Premium'),
    ('Suite', 'Suite')
ON CONFLICT (raw_room_type) DO NOTHING;

-- ==========================================
-- POPULATE DATE DIMENSION
-- ==========================================

INSERT INTO warehouse.dim_date
    (date_id, day, month, year, quarter, day_name)
SELECT
    d::DATE,
    EXTRACT(DAY FROM d)::INTEGER,
    EXTRACT(MONTH FROM d)::INTEGER,
    EXTRACT(YEAR FROM d)::INTEGER,
    EXTRACT(QUARTER FROM d)::INTEGER,
    TO_CHAR(d, 'FMDay')
FROM generate_series(
    DATE '2025-01-01',
    DATE '2027-12-31',
    INTERVAL '1 day'
) AS calendar(d)
ON CONFLICT (date_id) DO NOTHING;

-- ==========================================
-- DATABASE INDEXES FOR PERFORMANCE
-- ==========================================

CREATE INDEX IF NOT EXISTS idx_booking_property
ON warehouse.fact_booking(property_id);

CREATE INDEX IF NOT EXISTS idx_booking_guest
ON warehouse.fact_booking(guest_id);

CREATE INDEX IF NOT EXISTS idx_booking_date
ON warehouse.fact_booking(booking_date);

CREATE INDEX IF NOT EXISTS idx_inventory_date
ON warehouse.fact_inventory(inventory_date);

CREATE INDEX IF NOT EXISTS idx_stay_booking
ON warehouse.fact_stay(booking_id);

CREATE INDEX IF NOT EXISTS idx_review_stay
ON warehouse.fact_review(stay_id);

CREATE INDEX IF NOT EXISTS idx_staging_batch
ON staging.raw_records(batch_id, source_name);

CREATE INDEX IF NOT EXISTS idx_quarantine_batch
ON monitoring.quarantine(batch_id);

CREATE INDEX IF NOT EXISTS idx_pipeline_date
ON monitoring.pipeline_logs(execution_date);

-- ==========================================
-- VERIFY DATABASE TABLES
-- ==========================================

SELECT table_schema, table_name
FROM information_schema.tables
WHERE table_schema IN (
    'warehouse',
    'staging',
    'monitoring'
)
AND table_type = 'BASE TABLE'
ORDER BY table_schema, table_name; 