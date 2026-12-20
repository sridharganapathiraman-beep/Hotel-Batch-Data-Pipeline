import os
import argparse
import psycopg
from pathlib import Path
from datetime import date, timedelta
from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / ".env")


def get_connection():
    return psycopg.connect(
        host=os.getenv("DB_HOST", "127.0.0.1"),
        port=int(os.getenv("DB_PORT", "5432")),
        dbname=os.environ["POSTGRES_DB"],
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"]
    )


def backfill(start_date, end_date):

    if start_date > end_date:
        raise ValueError("Invalid date range")

    current_date = start_date
    total_days = 0
    total_records = 0

    print("===== BACKFILL STARTED =====")
    print("Start date:", start_date)
    print("End date:", end_date)

    with get_connection() as conn:

        while current_date <= end_date:

            with conn.transaction():

                with conn.cursor() as cur:

                    print(f"\nProcessing: {current_date}")

                    # Restore valid historical bookings
                    cur.execute("""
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
                            s.source_record_id,
                            p.property_id,
                            g.guest_id,
                            r.room_id,
                            (s.raw_data->>'booking_date')::DATE,
                            s.raw_data->>'currency',
                            NULLIF(
                                s.raw_data->>'room_rate',''
                            )::NUMERIC,
                            ROUND(
                                NULLIF(
                                    s.raw_data->>'room_rate',''
                                )::NUMERIC
                                * e.conversion_rate, 2
                            ),
                            s.raw_data->>'status'

                        FROM staging.raw_records s

                        JOIN warehouse.dim_property p
                        ON p.property_id =
                            s.raw_data->>'property_id'

                        JOIN warehouse.dim_guest g
                        ON g.guest_id =
                            s.raw_data->>'guest_id'

                        JOIN warehouse.room_mapping m
                        ON m.raw_room_type =
                            s.raw_data->>'room_type'

                        JOIN warehouse.dim_room r
                        ON r.room_type =
                            m.standard_room_type

                        JOIN warehouse.exchange_rates e
                        ON e.currency =
                            s.raw_data->>'currency'
                        AND e.rate_date =
                            (s.raw_data->>'booking_date')::DATE

                        WHERE s.source_name = 'bookings'
                        AND s.batch_id = 'INITIAL_LOAD_001'
                        AND (s.raw_data->>'booking_date')::DATE = %s
                        AND NULLIF(
                            s.raw_data->>'room_rate',''
                        )::NUMERIC > 0

                        ON CONFLICT (booking_id)
                        DO NOTHING
                    """, (current_date,))

                    restored = cur.rowcount

                    # Verify existing records
                    cur.execute("""
                        SELECT COUNT(*)
                        FROM warehouse.fact_booking
                        WHERE booking_date = %s
                    """, (current_date,))

                    records = cur.fetchone()[0]

                    total_records += records

                    # Store execution log
                    cur.execute("""
                        INSERT INTO monitoring.pipeline_logs (
                            batch_id,
                            pipeline_name,
                            execution_date,
                            start_time,
                            end_time,
                            records_loaded,
                            status
                        )
                        VALUES (
                            %s,
                            'Booking Backfill',
                            %s,
                            CURRENT_TIMESTAMP,
                            clock_timestamp(),
                            %s,
                            'SUCCESS'
                        )
                    """, (
                        f"BACKFILL_{current_date}",
                        current_date,
                        restored
                    ))

                    print("Records present:", records)
                    print("Missing records restored:", restored)
                    print("Status: SUCCESS")

            total_days += 1
            current_date += timedelta(days=1)

    print("\n===== BACKFILL SUMMARY =====")
    print("Days processed:", total_days)
    print("Total bookings verified:", total_records)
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

    backfill(args.start, args.end)