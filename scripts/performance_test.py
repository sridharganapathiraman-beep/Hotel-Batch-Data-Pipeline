import time
import shutil
from incremental_pipeline import get_connection

BATCH_SIZE = 50000
MULTIPLIER = 5
TIME_LIMIT = 1800

def performance_test():

    print("===== PERFORMANCE TEST STARTED =====")

    start_time = time.perf_counter()

    total_processed = 0
    batch_count = 0
    total_verified = 0

    with get_connection() as conn:

        with conn.cursor() as cur:

            cur.execute("""
                SELECT COUNT(*)
                FROM staging.raw_records
                WHERE batch_id = 'INITIAL_LOAD_001'
            """)

            original_count = cur.fetchone()[0]

            if original_count != 450000:
                raise ValueError("Unexpected source count")

            target = original_count * MULTIPLIER

            print("Original records:", original_count)
            print("Target records:", target)
            print("Batch size:", BATCH_SIZE)

            # Create isolated temporary table
            cur.execute("""
                CREATE TEMP TABLE performance_stage (
                    test_id BIGINT PRIMARY KEY,
                    source_name TEXT NOT NULL,
                    raw_data JSONB NOT NULL
                ) ON COMMIT PRESERVE ROWS
            """)

            conn.commit()

            for cycle in range(MULTIPLIER):

                print(f"\nStarting cycle {cycle + 1}/5")

                last_id = 0

                while True:

                    free_space = (
                        shutil.disk_usage("/").free
                        / (1024 ** 3)
                    )

                    if free_space < 1:
                        raise RuntimeError(
                            "Stopped due to low disk space"
                        )

                    batch_start = time.perf_counter()

                    cur.execute("""
                        SELECT staging_id,
                               source_name,
                               raw_data::TEXT
                        FROM staging.raw_records
                        WHERE batch_id = 'INITIAL_LOAD_001'
                        AND staging_id > %s
                        ORDER BY staging_id
                        LIMIT %s
                    """, (last_id, BATCH_SIZE))

                    records = cur.fetchall()

                    if not records:
                        break

                    last_id = records[-1][0]

                    # Reuse temporary storage
                    cur.execute("""
                        TRUNCATE TABLE performance_stage
                    """)

                    # PostgreSQL bulk loading
                    with cur.copy("""
                        COPY performance_stage
                        (test_id, source_name, raw_data)
                        FROM STDIN
                    """) as copy:

                        for index, record in enumerate(records):

                            copy.write_row((
                                total_processed + index + 1,
                                record[1],
                                record[2]
                            ))

                    # Validate batch
                    cur.execute("""
                        SELECT COUNT(*)
                        FROM performance_stage
                        WHERE raw_data IS NOT NULL
                        AND source_name IS NOT NULL
                    """)

                    verified = cur.fetchone()[0]

                    if verified != len(records):
                        raise ValueError(
                            "Batch verification failed"
                        )

                    conn.commit()

                    total_processed += len(records)
                    total_verified += verified
                    batch_count += 1

                    batch_time = (
                        time.perf_counter() - batch_start
                    )

                    print(
                        f"Batch {batch_count}/45 | "
                        f"Records: {len(records)} | "
                        f"Time: {batch_time:.2f}s"
                    )

                    del records

    elapsed = time.perf_counter() - start_time

    throughput = total_processed / elapsed

    passed = (
        total_processed == target
        and total_verified == target
        and elapsed <= TIME_LIMIT
    )

    print("\n===== PERFORMANCE TEST REPORT =====")
    print("Original records:", original_count)
    print("Volume multiplier:", MULTIPLIER)
    print("Target records:", target)
    print("Records processed:", total_processed)
    print("Records verified:", total_verified)
    print("Total batches:", batch_count)
    print("Batch size:", BATCH_SIZE)
    print("Execution time (seconds):", round(elapsed, 2))
    print("Execution time (minutes):", round(elapsed / 60, 2))
    print("Records per second:", round(throughput, 2))
    print("Time limit: 30 minutes")
    print("Staging benchmark:", "PASS" if passed else "FAIL")


if __name__ == "__main__":
    performance_test()