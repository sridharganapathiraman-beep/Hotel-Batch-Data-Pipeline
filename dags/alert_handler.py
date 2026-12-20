import os
import logging
import psycopg

logger = logging.getLogger(__name__)


def failure_alert(context):

    task_instance = context["task_instance"]

    dag_id = task_instance.dag_id
    task_id = task_instance.task_id
    run_id = context["run_id"]
    error = str(context.get("exception", "Unknown error"))

    message = (
        f"Pipeline Failure\n"
        f"DAG: {dag_id}\n"
        f"Task: {task_id}\n"
        f"Run: {run_id}\n"
        f"Error: {error[:500]}"
    )

    logger.error(message)

    try:
        with psycopg.connect(
            host=os.getenv("DB_HOST", "hotel-postgres"),
            port=5432,
            dbname=os.environ["POSTGRES_DB"],
            user=os.environ["POSTGRES_USER"],
            password=os.environ["POSTGRES_PASSWORD"],
            connect_timeout=10
        ) as conn:

            with conn.cursor() as cur:

                cur.execute("""
                    INSERT INTO monitoring.alerts
                    (
                        batch_id,
                        alert_type,
                        alert_message,
                        delivery_status
                    )
                    VALUES (%s, %s, %s, %s)
                """, (
                    run_id[:100],
                    "PIPELINE_FAILURE",
                    message,
                    "PENDING"
                ))

        logger.info("Failure alert recorded successfully")

    except Exception:
        logger.exception("Unable to store failure alert")
        raise