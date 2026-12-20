import os
import logging
import smtplib
import psycopg
from email.message import EmailMessage

logger = logging.getLogger(__name__)


def failure_alert(context):

    task = context["task_instance"]

    dag_id = task.dag_id
    task_id = task.task_id
    run_id = context["run_id"]

    error = str(
        context.get("exception", "Unknown error")
    )

    message = (
        "HOTEL DATA PIPELINE FAILURE ALERT\n\n"
        f"Pipeline: {dag_id}\n"
        f"Failed Task: {task_id}\n"
        f"Execution ID: {run_id}\n"
        f"Error: {error[:500]}\n\n"
        "Please investigate the Airflow task logs."
    )

    logger.error(message)

    email = EmailMessage()
    email["Subject"] = f"Pipeline Failure - {dag_id}"
    email["From"] = "airflow@hotel.example"
    email["To"] = "engineer@hotel.example"
    email.set_content(message)

    delivery_status = "FAILED"

    try:
        with smtplib.SMTP(
            "mailpit", 1025, timeout=15
        ) as server:
            server.send_message(email)

        delivery_status = "SENT"
        logger.info("Alert delivered to Mailpit")

    except Exception:
        logger.exception("Email delivery failed")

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
                INSERT INTO monitoring.alerts (
                    batch_id,
                    alert_type,
                    alert_message,
                    delivery_status,
                    sent_at
                )
                VALUES (
                    %s, %s, %s, %s,
                    CASE WHEN %s = 'SENT'
                    THEN CURRENT_TIMESTAMP
                    ELSE NULL END
                )
            """, (
                run_id[:100],
                "PIPELINE_FAILURE",
                message,
                delivery_status,
                delivery_status
            ))

    logger.info("Alert recorded in PostgreSQL")