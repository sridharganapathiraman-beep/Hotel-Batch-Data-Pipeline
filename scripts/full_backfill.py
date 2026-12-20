import os
import argparse
import psycopg
from pathlib import Path
from datetime import date, timedelta
from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / ".env")


# PostgreSQL database connection
def get_connection():
    return psycopg.connect(
        host=os.getenv("DB_HOST", "127.0.0.1"),
        port=int(os.getenv("DB_PORT", "5432")),
        dbname=os.environ["POSTGRES_DB"],
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"]
    )


# Import existing transformation and upsert logic
from incremental_pipeline import process_record


def prepare_source(cur):

    cur.execute("""
        CREATE TEMP TABLE backfill_source AS

        SELECT DISTINCT ON (source_name, record_id)
            source_name,
            record_id,
            raw_data,

            CASE source_name
                WHEN 'bookings'
                THEN (raw_data->>'booking_date')::DATE

                WHEN 'inventory'
                THEN (raw_data->>'inventory_date')::DATE

                WHEN 'stays'
                THEN (raw_data->>'check_in')::DATE

                WHEN 'reviews'
                THEN (raw_data->>'review_date')::DATE
            END AS business_date

        FROM (
            SELECT
                source_name,
                source_record_id AS record_id,
                raw_data,
                0 AS priority,
                staging_id AS sequence_id,
                extracted_at AS event_time
            FROM staging.raw_records
            WHERE batch_id = 'INITIAL_LOAD_001'

            UNION ALL

            SELECT
                source_name,
                record_id,
                raw_data,
                1 AS priority,
                event_id AS sequence_id,
                updated_at AS event_time
            FROM staging.incoming_data

        ) combined

        WHERE source_name IN (
            'bookings',
            'inventory',
            'stays',
            'reviews'
        )

        ORDER BY
            source_name,
            record_id,
            priority DESC,
            event_time DESC,
            sequence_id DESC
    """)

    cur.execute("""
        CREATE INDEX idx_backfill_source
        ON backfill_source(source_name, business_date)
    """)


def run_backfill(start_date, end_date):

    if start_date > end_date:
        raise ValueError("Invalid date range")

    sources = [
        "bookings",
        "inventory",
        "stays",
        "reviews"
    ]

    total_processed = 0
    total_excluded = 0
    total_days = 0

    print("===== FULL BACKFILL STARTED =====")
    print("Start Date:", start_date)
    print("End Date:", end_date)

    with get_connection() as conn:

        with conn.cursor() as cur:

            prepare_source(cur)

            cur.execute("""
                CREATE INDEX IF NOT EXISTS
                idx_quarantine_source_record
                ON monitoring.quarantine
                (source_name, record_id)
            """)

        conn.commit()

        current_date = start_date

        while current_date <= end_date:

            print(f"\nProcessing date: {current_date}")

            daily_processed = 0
            daily_excluded = 0

            with conn.transaction():

                with conn.cursor() as cur:

                    for source in sources:

                        cur.execute("""
                            SELECT
                                b.record_id,
                                b.raw_data,

                                EXISTS (
                                    SELECT 1
                                    FROM monitoring.quarantine q
                                    WHERE q.source_name =
                                        b.source_name
                                    AND q.record_id =
                                        b.record_id
                                    AND q.raw_data = b.raw_data
                                ) AS rejected

                            FROM backfill_source b

                            WHERE b.source_name = %s
                            AND b.business_date = %s
                        """, (source, current_date))

                        records = cur.fetchall()

                        processed = 0
                        excluded = 0

                        for record_id, data, rejected in records:

                            if rejected:
                                excluded += 1
                                continue

                            process_record(
                                cur,
                                source,
                                data
                            )

                            processed += 1

                        daily_processed += processed
                        daily_excluded += excluded

                        print(
                            f"{source}: "
                            f"{processed} processed, "
                            f"{excluded} quarantined"
                        )

                    # Save backfill execution logs
                    cur.execute("""
                        INSERT INTO monitoring.pipeline_logs (
                            batch_id,
                            pipeline_name,
                            execution_date,
                            start_time,
                            end_time,
                            records_extracted,
                            records_loaded,
                            records_rejected,
                            status
                        )
                        VALUES (
                            %s,
                            'Full Historical Backfill',
                            %s,
                            CURRENT_TIMESTAMP,
                            clock_timestamp(),
                            %s,
                            %s,
                            %s,
                            'SUCCESS'
                        )
                    """, (
                        f"FULL_BACKFILL_{current_date}",
                        current_date,
                        daily_processed + daily_excluded,
                        daily_processed,
                        daily_excluded
                    ))

            total_processed += daily_processed
            total_excluded += daily_excluded
            total_days += 1

            print("Daily status: SUCCESS")

            current_date += timedelta(days=1)

    print("\n===== FULL BACKFILL SUMMARY =====")
    print("Days processed:", total_days)
    print("Datasets processed:", len(sources))
    print("Valid records processed:", total_processed)
    print("Quarantined records excluded:", total_excluded)
    print("Backfill status: SUCCESS")


if __name__ == "__main__":

    parser = argparse.ArgumentParser()

    parser.add_argument(
        "--start",
        type=date.fromisoformat,
        required=True
    )

    parser.add_argument(
        "--end",
        type=date.fromisoformat,
        required=True
    )

    args = parser.parse_args()

    run_backfill(args.start, args.end)