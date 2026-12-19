-- INCREMENTAL LOADING SETUP

BEGIN;

-- Create simulated incoming data table
CREATE TABLE IF NOT EXISTS staging.incoming_data (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,
    source_name VARCHAR(50) NOT NULL,
    record_id VARCHAR(100) NOT NULL,
    raw_data JSONB NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp()
);

-- Create index for faster incremental extraction
CREATE INDEX IF NOT EXISTS idx_incremental_data
ON staging.incoming_data (
    source_name,
    updated_at,
    event_id
);

-- Initialize watermarks for six datasets
INSERT INTO monitoring.watermark (
    source_name,
    last_processed_timestamp,
    last_record_id
)
VALUES
    ('properties', '1970-01-01 00:00:00+00', '0'),
    ('guests', '1970-01-01 00:00:00+00', '0'),
    ('bookings', '1970-01-01 00:00:00+00', '0'),
    ('inventory', '1970-01-01 00:00:00+00', '0'),
    ('stays', '1970-01-01 00:00:00+00', '0'),
    ('reviews', '1970-01-01 00:00:00+00', '0')
ON CONFLICT (source_name) DO NOTHING;

-- Identify unprocessed records
CREATE OR REPLACE VIEW staging.pending_records AS
SELECT
    i.event_id,
    i.source_name,
    i.record_id,
    i.raw_data,
    i.updated_at
FROM staging.incoming_data i
JOIN monitoring.watermark w
ON i.source_name = w.source_name
WHERE (i.updated_at, i.event_id) >
      (w.last_processed_timestamp,
       COALESCE(w.last_record_id, '0')::BIGINT);

-- Verify watermark initialization
SELECT
    source_name,
    last_processed_timestamp,
    last_record_id
FROM monitoring.watermark
ORDER BY source_name;

COMMIT;