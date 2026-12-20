import os
import csv
import json
import psycopg
from pathlib import Path
from dotenv import load_dotenv
from psycopg.types.json import Jsonb

# Load database credentials
BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(BASE_DIR / ".env")

# PostgreSQL connection
conn = psycopg.connect(
    host="127.0.0.1",
    port=5432,
    dbname=os.getenv("POSTGRES_DB"),
    user=os.getenv("POSTGRES_USER"),
    password=os.getenv("POSTGRES_PASSWORD")
)

print("Database connected successfully")

# Source dataset configuration
DATA_DIR = BASE_DIR / "data" / "raw"

sources = [
    ("properties.csv", "property_id"),
    ("guests.csv", "guest_id"),
    ("bookings.csv", "booking_id"),
    ("inventory.csv", None),
    ("stays.csv", "stay_id"),
    ("api_reviews.json", "review_id")
]

BATCH_ID = "INITIAL_LOAD_001"

# Extract CSV and JSON records
def extract_records(file_path):
    with open(file_path, "r", encoding="utf-8",
              newline="") as file:

        if file_path.suffix == ".json":
            yield from json.load(file)
        else:
            yield from csv.DictReader(file)

# Load records into staging table
def load_staging():
    total_records = 0

    with conn.cursor() as cur:

        # Prevent duplicate initial batches on rerun
        cur.execute("""
            DELETE FROM staging.raw_records
            WHERE batch_id = %s
        """, (BATCH_ID,))

        for filename, key in sources:

            file_path = DATA_DIR / filename
            source_name = "reviews" if filename == "api_reviews.json" else file_path.stem
            count = 0

            print(f"Processing {filename}...")

            with cur.copy("""
                COPY staging.raw_records
                (batch_id, source_name,
                 source_record_id, raw_data)
                FROM STDIN
            """) as copy:

                for record in extract_records(file_path):

                    if key:
                        record_id = record.get(key)
                    else:
                        record_id = (
                            f"{record['property_id']}_"
                            f"{record['inventory_date']}_"
                            f"{record['room_type']}"
                        )

                    copy.write_row((
                        BATCH_ID,
                        source_name,
                        record_id,
                        Jsonb(record)
                    ))

                    count += 1

            total_records += count
            print(f"{source_name}: {count} records loaded")

        # Verify staging record count
        cur.execute("""
            SELECT COUNT(*)
            FROM staging.raw_records
            WHERE batch_id = %s
        """, (BATCH_ID,))

        database_count = cur.fetchone()[0]

        if database_count != total_records or total_records != 450000:
            raise ValueError("Record count verification failed")

    conn.commit()

    print("\n===== ETL EXTRACTION SUMMARY =====")
    print("Database connection: SUCCESS")
    print("Records extracted:", total_records)
    print("Records staged:", database_count)
    print("Batch ID:", BATCH_ID)
    print("Extraction status: SUCCESS")

# Execute pipeline
try:
    load_staging()

except Exception as error:
    conn.rollback()
    print("Pipeline failed:", error)
    raise

finally:
    conn.close()