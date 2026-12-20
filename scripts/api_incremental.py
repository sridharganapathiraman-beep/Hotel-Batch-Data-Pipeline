import json
from pathlib import Path
from psycopg.types.json import Jsonb
from incremental_pipeline import get_connection

BASE_DIR = Path(__file__).resolve().parent.parent

API_FILE = BASE_DIR / "data" / "raw" / "api_reviews.json"


def integrate_api_data():

    print("===== API INCREMENTAL INTEGRATION =====")

    with open(API_FILE, "r", encoding="utf-8") as file:
        reviews = json.load(file)

    print("API records received:", len(reviews))

    with get_connection() as conn:

        with conn.cursor() as cur:

            # Create temporary staging table
            cur.execute("""
                CREATE TEMP TABLE api_review_stage (
                    review_id VARCHAR(100) PRIMARY KEY,
                    raw_data JSONB NOT NULL
                ) ON COMMIT DROP
            """)

            # Bulk load API records
            with cur.copy("""
                COPY api_review_stage
                (review_id, raw_data)
                FROM STDIN
            """) as copy:

                for review in reviews:
                    copy.write_row((
                        review["review_id"],
                        Jsonb(review)
                    ))

            print("Temporary staging completed")

            # Prevent simultaneous incoming updates
            cur.execute("""
                LOCK TABLE staging.incoming_data
                IN SHARE ROW EXCLUSIVE MODE
            """)

            # Identify new and modified reviews
            cur.execute("""
                WITH existing_reviews AS (

                    SELECT DISTINCT ON (record_id)
                        record_id,
                        raw_data
                    FROM (

                        SELECT
                            source_record_id AS record_id,
                            raw_data,
                            0 AS priority,
                            staging_id AS sequence_id
                        FROM staging.raw_records
                        WHERE source_name = 'reviews'
                        AND batch_id = 'INITIAL_LOAD_001'

                        UNION ALL

                        SELECT
                            record_id,
                            raw_data,
                            1 AS priority,
                            event_id AS sequence_id
                        FROM staging.incoming_data
                        WHERE source_name = 'reviews'

                    ) combined

                    ORDER BY record_id,
                             priority DESC,
                             sequence_id DESC
                )

                INSERT INTO staging.incoming_data (
                    source_name,
                    record_id,
                    raw_data
                )

                SELECT
                    'reviews',
                    a.review_id,
                    a.raw_data

                FROM api_review_stage a

                LEFT JOIN existing_reviews e
                ON a.review_id = e.record_id

                WHERE e.record_id IS NULL
                OR a.raw_data IS DISTINCT FROM e.raw_data
            """)

            changed_records = cur.rowcount

            unchanged_records = (
                len(reviews) - changed_records
            )

        conn.commit()

    print("\n===== API INTEGRATION SUMMARY =====")
    print("Total API records:", len(reviews))
    print("New or updated records:", changed_records)
    print("Unchanged records:", unchanged_records)
    print("Integration status: SUCCESS")


if __name__ == "__main__":
    integrate_api_data()