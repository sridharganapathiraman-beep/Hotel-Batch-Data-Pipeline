from airflow.sdk import DAG, task, Param, get_current_context
from datetime import timedelta, date
import pendulum
import subprocess
import sys
from alert_handler import failure_alert


with DAG(
    dag_id="hotel_historical_backfill",
    description="Historical hotel data recovery and reprocessing",
    start_date=pendulum.datetime(
        2026, 12, 15,
        tz="Asia/Kolkata"
    ),
    schedule=None,
    catchup=False,
    max_active_runs=1,

    default_args={
        "owner": "Sridhar",
        "retries": 2,
        "retry_delay": timedelta(minutes=1),
        "on_failure_callback": failure_alert
    },

    params={
        "start_date": Param(
            "2025-01-01",
            type="string",
            format="date",
            title="Backfill Start Date"
        ),

        "end_date": Param(
            "2025-01-07",
            type="string",
            format="date",
            title="Backfill End Date"
        )
    },

    tags=["Hotel", "Backfill", "Recovery"]

) as dag:

    @task
    def validate_dates():

        context = get_current_context()

        start = date.fromisoformat(
            context["params"]["start_date"]
        )

        end = date.fromisoformat(
            context["params"]["end_date"]
        )

        if start > end:
            raise ValueError("Invalid date range")

        print("Start date:", start)
        print("End date:", end)
        print("Date validation successful")


    @task
    def execute_backfill():

        context = get_current_context()

        start = context["params"]["start_date"]
        end = context["params"]["end_date"]

        subprocess.run(
            [
                sys.executable,
                "/opt/airflow/scripts/full_backfill.py",
                "--start",
                start,
                "--end",
                end
            ],
            check=True
        )

        print("Historical backfill completed successfully")


    validate_dates() >> execute_backfill()