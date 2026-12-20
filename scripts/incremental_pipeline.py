import os
from pathlib import Path
from datetime import datetime, timezone
from decimal import Decimal
from uuid import uuid4

import psycopg
from psycopg import sql
from psycopg.types.json import Jsonb
from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / ".env")


# Database connection
def get_connection():
    return psycopg.connect(
        host=os.getenv("DB_HOST", "127.0.0.1"),
        port=int(os.getenv("DB_PORT", "5432")),
        dbname=os.getenv("POSTGRES_DB"),
        user=os.getenv("POSTGRES_USER"),
        password=os.getenv("POSTGRES_PASSWORD")
    )


# Processing order
SOURCES = [
    "properties",
    "guests",
    "bookings",
    "inventory",
    "stays",
    "reviews"
]


# Standardize room categories
def get_room_id(cur, room_type):

    cur.execute("""
        SELECT r.room_id
        FROM warehouse.dim_room r
        JOIN warehouse.room_mapping m
        ON r.room_type = m.standard_room_type
        WHERE m.raw_room_type = %s
    """, (room_type,))

    result = cur.fetchone()

    if result is None:
        raise ValueError("UNKNOWN_ROOM_TYPE")

    return result[0]


# Currency conversion
def convert_currency(cur, currency, rate, booking_date):

    cur.execute("""
        SELECT conversion_rate
        FROM warehouse.exchange_rates
        WHERE currency = %s
        AND rate_date = %s
    """, (currency, booking_date))

    result = cur.fetchone()

    if result is None:
        raise ValueError("MISSING_EXCHANGE_RATE")

    return round(rate * result[0], 2)


# Reusable upsert function
def upsert(cur, table, data, keys):

    columns = list(data.keys())

    updates = [
        sql.SQL("{} = EXCLUDED.{}").format(
            sql.Identifier(column),
            sql.Identifier(column)
        )
        for column in columns
        if column not in keys
    ]

    query = sql.SQL("""
        INSERT INTO warehouse.{} ({})
        VALUES ({})
        ON CONFLICT ({})
        DO UPDATE SET {}
    """).format(
        sql.Identifier(table),
        sql.SQL(", ").join(map(sql.Identifier, columns)),
        sql.SQL(", ").join(
            [sql.Placeholder()] * len(columns)
        ),
        sql.SQL(", ").join(map(sql.Identifier, keys)),
        sql.SQL(", ").join(updates)
    )

    cur.execute(query, tuple(data.values()))


# Process individual records
def process_record(cur, source, data):

    if source == "properties":

        upsert(cur, "dim_property", {
            "property_id": data["property_id"],
            "property_name": data["property_name"],
            "city": data["city"],
            "state": data["state"],
            "total_rooms": int(data["total_rooms"]),
            "star_rating": int(data["star_rating"])
        }, ["property_id"])

    elif source == "guests":

        upsert(cur, "dim_guest", {
            "guest_id": data["guest_id"],
            "guest_name": data["guest_name"],
            "email": data["email"].strip().lower(),
            "phone": data["phone"],
            "city": data["city"],
            "country": data["country"]
        }, ["guest_id"])

    elif source == "bookings":

        if data.get("room_rate") in (None, ""):
            raise ValueError("MISSING_RATE")

        rate = Decimal(str(data["room_rate"]))

        if not rate.is_finite() or rate <= 0:
            raise ValueError("INVALID_RATE")

        room_id = get_room_id(
            cur, data["room_type"]
        )

        rate_inr = convert_currency(
            cur,
            data["currency"],
            rate,
            data["booking_date"]
        )

        upsert(cur, "fact_booking", {
            "booking_id": data["booking_id"],
            "property_id": data["property_id"],
            "guest_id": data["guest_id"],
            "room_id": room_id,
            "booking_date": data["booking_date"],
            "currency": data["currency"],
            "room_rate": rate,
            "room_rate_inr": rate_inr,
            "status": data["status"]
        }, ["booking_id"])

    elif source == "inventory":

        room_id = get_room_id(
            cur, data["room_type"]
        )

        total = int(data["total_rooms"])
        occupied = int(data["occupied_rooms"])
        available = int(data["available_rooms"])

        if min(total, occupied, available) < 0:
            raise ValueError("NEGATIVE_INVENTORY")

        if occupied + available != total:
            raise ValueError("INVALID_INVENTORY")

        upsert(cur, "fact_inventory", {
            "property_id": data["property_id"],
            "room_id": room_id,
            "inventory_date": data["inventory_date"],
            "total_rooms": total,
            "occupied_rooms": occupied,
            "available_rooms": available
        }, ["property_id", "room_id", "inventory_date"])

    elif source == "stays":

        cur.execute("""
            SELECT property_id, guest_id, room_id
            FROM warehouse.fact_booking
            WHERE booking_id = %s
        """, (data["booking_id"],))

        booking = cur.fetchone()

        if booking is None:
            raise ValueError("MISSING_BOOKING")

        if (
            booking[0] != data["property_id"]
            or booking[1] != data["guest_id"]
            or booking[2] != get_room_id(cur, data["room_type"])
        ):
            raise ValueError("BOOKING_DETAILS_MISMATCH")

        upsert(cur, "fact_stay", {
            "stay_id": data["stay_id"],
            "booking_id": data["booking_id"],
            "property_id": booking[0],
            "guest_id": booking[1],
            "room_id": booking[2],
            "check_in": data["check_in"],
            "check_out": data["check_out"],
            "stay_duration": int(data["stay_duration"])
        }, ["stay_id"])

    elif source == "reviews":

        rating = int(data["rating"])

        if not 1 <= rating <= 5:
            raise ValueError("INVALID_RATING")

        cur.execute("""
            SELECT property_id, guest_id
            FROM warehouse.fact_stay
            WHERE stay_id = %s
        """, (data["stay_id"],))

        stay = cur.fetchone()

        if stay is None:
            raise ValueError("MISSING_STAY")

        if stay != (data["property_id"], data["guest_id"]):
            raise ValueError("STAY_DETAILS_MISMATCH")

        upsert(cur, "fact_review", {
            "review_id": data["review_id"],
            "stay_id": data["stay_id"],
            "guest_id": data["guest_id"],
            "property_id": data["property_id"],
            "review_date": data["review_date"],
            "rating": rating,
            "review_text": data["review_text"]
        }, ["review_id"])


# Main incremental pipeline
def run_pipeline():

    batch_id = "INC_" + uuid4().hex[:16]
    start_time = datetime.now(timezone.utc)

    total_detected = 0
    total_processed = 0
    total_rejected = 0

    with get_connection() as conn:

        with conn.cursor() as cur:

            print("Database connected successfully")
            print("\n===== INCREMENTAL PIPELINE =====")

            # Prevent simultaneous watermark updates
            cur.execute("""
                SELECT source_name
                FROM monitoring.watermark
                ORDER BY source_name
                FOR UPDATE
            """)

            if len(cur.fetchall()) != 6:
                raise RuntimeError("Watermark setup incomplete")

            # Keep the incoming test batch stable
            cur.execute("""
                LOCK TABLE staging.incoming_data
                IN SHARE MODE
            """)

            for source in SOURCES:

                cur.execute("""
                    SELECT event_id, record_id,
                           raw_data, updated_at
                    FROM staging.pending_records
                    WHERE source_name = %s
                    ORDER BY updated_at, event_id
                """, (source,))

                records = cur.fetchall()

                processed = 0
                rejected = 0

                total_detected += len(records)

                for event_id, record_id, data, updated_at in records:

                    try:
                        with conn.transaction():
                            process_record(cur, source, data)

                        processed += 1

                    except (
                        ValueError,
                        KeyError,
                        psycopg.IntegrityError,
                        psycopg.DataError
                    ) as error:

                        reason = (
                            str(error)[:100]
                            if isinstance(error, ValueError)
                            else type(error).__name__
                        )

                        cur.execute("""
                            INSERT INTO monitoring.quarantine
                            (
                                batch_id,
                                source_name,
                                record_id,
                                raw_data,
                                reason_code,
                                error_description
                            )
                            VALUES (%s, %s, %s, %s, %s, %s)
                        """, (
                            batch_id,
                            source,
                            record_id,
                            Jsonb(data),
                            reason,
                            str(error)
                        ))

                        rejected += 1

                # Update watermark
                if records:

                    last_record = records[-1]

                    cur.execute("""
                        UPDATE monitoring.watermark
                        SET last_processed_timestamp = %s,
                            last_record_id = %s,
                            updated_at = CURRENT_TIMESTAMP
                        WHERE source_name = %s
                    """, (
                        last_record[3],
                        str(last_record[0]),
                        source
                    ))

                total_processed += processed
                total_rejected += rejected

                print(
                    f"{source}: {processed} processed, "
                    f"{rejected} rejected"
                )

            # Check remaining records
            cur.execute("""
                SELECT COUNT(*)
                FROM staging.pending_records
            """)

            pending = cur.fetchone()[0]

            status = (
                "SUCCESS"
                if total_rejected == 0
                else "COMPLETED_WITH_REJECTIONS"
            )

            # Save execution details
            cur.execute("""
                INSERT INTO monitoring.pipeline_logs
                (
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
                    %s, %s, CURRENT_DATE, %s,
                    clock_timestamp(), %s, %s, %s, %s
                )
            """, (
                batch_id,
                "Incremental ETL Pipeline",
                start_time,
                total_detected,
                total_processed,
                total_rejected,
                status
            ))

        conn.commit()

    print("\n===== EXECUTION SUMMARY =====")
    print("Records detected:", total_detected)
    print("Records processed:", total_processed)
    print("Records rejected:", total_rejected)
    print("Pending records:", pending)
    print("Pipeline status:", status)


if __name__ == "__main__":
    run_pipeline()