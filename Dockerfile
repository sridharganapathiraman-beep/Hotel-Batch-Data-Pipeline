FROM apache/airflow:3.4.1

USER airflow

COPY requirements.txt /requirements.txt

RUN pip install --no-cache-dir \
    "apache-airflow==${AIRFLOW_VERSION}" \
    -r /requirements.txt

WORKDIR /opt/airflow

COPY --chown=airflow:root scripts/ /opt/airflow/scripts/
COPY --chown=airflow:root sql/ /opt/airflow/sql/
COPY --chown=airflow:root dags/ /opt/airflow/dags/