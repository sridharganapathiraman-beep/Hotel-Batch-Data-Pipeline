from airflow.sdk import DAG, task
from datetime import timedelta
import pendulum
from alert_handler import failure_alert

with DAG(
    dag_id="hotel_failure_test",
    description="Test automatic retries and failure alerts",
    start_date=pendulum.datetime(
        2026, 12, 15, tz="Asia/Kolkata"
    ),
    schedule=None,
    catchup=False,
    default_args={
        "owner": "Sridhar",
        "retries": 2,
        "retry_delay": timedelta(seconds=15),
        "on_failure_callback": failure_alert
    },
    tags=["Testing", "Monitoring"]
) as dag:

    @task
    def simulate_failure():
        print("Testing failure recovery mechanism")
        raise ValueError("Simulated ETL pipeline failure")

    simulate_failure()