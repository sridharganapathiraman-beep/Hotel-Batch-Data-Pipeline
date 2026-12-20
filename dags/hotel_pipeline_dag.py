from airflow.sdk import DAG, task
from datetime import timedelta
from pathlib import Path
from alert_handler import failure_alert
import pendulum
import subprocess
import sys
import os


# Database connection
def get_connection():
    import psycopg

    return psycopg.connect(
        host=os.getenv("DB_HOST", "hotel-postgres"),
        port=5432,
        dbname=os.environ["POSTGRES_DB"],
        user=os.environ["POSTGRES_USER"],
        password=os.environ["POSTGRES_PASSWORD"]
    )


# Execute SQL files
def execute_sql(filename):
    file_path = Path("/opt/airflow/sql") / filename

    with get_connection() as conn:
        conn.autocommit = True

        with conn.cursor() as cur:
            cur.execute(file_path.read_text())

    print(f"{filename} executed successfully")


# Airflow workflow configuration
with DAG(
    dag_id="hotel_batch_data_pipeline",
    description="Automated Hotel Analytics ETL Pipeline",
    start_date=pendulum.datetime(
        2026, 12, 15, tz="Asia/Kolkata"
    ),
    schedule="0 2 * * *",
    catchup=False,
    max_active_runs=1,
    default_args={
        "owner": "Sridhar",
        "retries": 2,
        "retry_delay": timedelta(minutes=2),
        "on_failure_callback": failure_alert
    },
    tags=["Hotel", "ETL", "Data Engineering"]
) as dag:

    # Task 1 - Database connectivity
    @task
    def check_database():
        with get_connection() as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT 1")
                print("Database connection successful")
    @task
    def extract_api_data():
        subprocess.run(
            [
                sys.executable,
                "/opt/airflow/scripts/extract_api.py"
            ],
            check=True
        )    
        print("API extraction successful")

    @task
    def integrate_api_reviews():
        subprocess.run(
            [
                sys.executable,
                "/opt/airflow/scripts/api_incremental.py"
            ],
            check=True
        )
        print("API incremental integration successful")

    # Task 2 - Detect new records
    @task
    def detect_new_records():
        with get_connection() as conn:
            with conn.cursor() as cur:
                cur.execute("""
                    SELECT COUNT(*)
                    FROM staging.pending_records
                """)

                result = cur.fetchone()[0]
                print("Pending records:", result)

    # Task 3 - Incremental processing
    @task
    def incremental_etl():
        subprocess.run(
            [
                sys.executable,
                "/opt/airflow/scripts/incremental_pipeline.py"
            ],
            check=True
        )

    # Task 4 - Data quality validation
    @task
    def data_quality_checks():
        execute_sql("daily_quality.sql")

    # Task 5 - Reconciliation
    @task
    def daily_reconciliation():
        execute_sql("adjusted_reconciliation.sql")

    # Task 6 - Final verification
    @task
    def verify_pipeline():

        with get_connection() as conn:
            with conn.cursor() as cur:

                cur.execute("""
                    SELECT COUNT(*),
                    COUNT(*) FILTER (WHERE status = 'FAIL')
                    FROM monitoring.data_quality
                    WHERE batch_id = 'DAILY_CHECK_001'
                """)

                checks, quality_failures = cur.fetchone()

                cur.execute("""
                    SELECT COUNT(*),
                    COUNT(*) FILTER (WHERE status = 'FAIL')
                    FROM monitoring.reconciliation
                    WHERE batch_id = 'ADJUSTED_CHECK_001'
                """)

                days, reconciliation_failures = cur.fetchone()

                print("Quality checks:", checks)
                print("Quality failures:", quality_failures)
                print("Reconciliation checks:", days)
                print("Reconciliation failures:",
                      reconciliation_failures)

                if checks != 11 or days == 0:
                    raise ValueError("Missing validation results")

                if quality_failures or reconciliation_failures:
                    raise ValueError("Pipeline validation failed")

                print("PIPELINE EXECUTED SUCCESSFULLY")

    # Define execution sequence
    (
               check_database()
        >> extract_api_data()
        >> integrate_api_reviews()
        >> detect_new_records()
        >> incremental_etl()
        >> data_quality_checks()
        >> daily_reconciliation()
        >> verify_pipeline()
    )