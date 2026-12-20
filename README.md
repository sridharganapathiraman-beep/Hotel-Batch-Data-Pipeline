# Hotel Batch Data Pipeline

[![Open in GitHub Codespaces](https://github.com/codespaces/badge.svg)](https://codespaces.new/sridharganapathiraman-beep/Hotel-Batch-Data-Pipeline)

An incremental and monitored ETL pipeline designed to automate hotel data processing, validation and analytics warehouse integration.

## Project Overview

This project simulates a Guwahati-based online travel agency managing 14 hotel properties. It processes approximately 450,000 synthetic records from CSV files and a REST API into a centralized PostgreSQL analytics warehouse.

The pipeline supports incremental loading, automated orchestration, data quality validation, failure notifications and historical data recovery.

## Technology Stack

| Technology | Purpose |
|---|---|
| Python | ETL pipeline development |
| PostgreSQL | Analytics data warehouse |
| SQL | Data transformation and validation |
| Apache Airflow | Workflow orchestration |
| Docker | Containerization |
| Docker Compose | Service management |
| Flask | Simulated REST API |
| Pandas | Data manipulation |
| NumPy | Synthetic data generation |
| Faker | Synthetic customer profiles |
| Psycopg | PostgreSQL connectivity |
| Mailpit | Failure notification testing |
| GitHub Codespaces | Development environment |

## System Architecture

```mermaid
flowchart TD
    A[Hotel CSV Files] --> C[Python Extraction]
    B[Flask REST API] --> C
    C --> D[PostgreSQL Staging]
    D --> E[Data Transformation]
    E --> F[Data Quality Validation]
    F -->|Valid| G[Incremental Upserts]
    F -->|Invalid| H[Quarantine]
    G --> I[Analytics Warehouse]
    I --> J[Daily Reconciliation]
    J --> K[Quality Reports]
    L[Apache Airflow] --> C
    L --> G
    L --> J
    L --> M[Mailpit Failure Alerts]
```

## Dataset Overview

The dataset is synthetically generated using Python, Faker and NumPy.

| Dataset | Initial Records |
|---|---:|
| Hotel Properties | 14 |
| Guest Profiles | 50,500 |
| Hotel Bookings | 150,000 |
| Room Inventory | 20,440 |
| Guest Stays | 125,000 |
| Customer Reviews | 104,046 |
| **Total** | **450,000** |

## Key Features

- Automated batch ETL processing
- CSV and REST API extraction
- Watermark-based incremental loading
- Idempotent PostgreSQL upserts
- Currency standardization
- Duplicate record detection
- Referential integrity validation
- Automated data quality checks
- Quarantine management with reason codes
- Daily data reconciliation
- Scheduled Airflow workflows
- Automatic task retries
- Email notification testing using Mailpit
- Date-range historical backfills
- Batch processing performance benchmarking

## Data Warehouse Design

The warehouse uses four shared dimension tables and four fact tables.

### Dimension Tables

| Table | Description |
|---|---|
| dim_property | Hotel property information |
| dim_guest | Customer profiles |
| dim_room | Standardized room categories |
| dim_date | Calendar information |

### Fact Tables

| Table | Description |
|---|---|
| fact_booking | Booking transactions |
| fact_inventory | Daily room availability |
| fact_stay | Guest stay information |
| fact_review | Customer ratings and reviews |

### Data Model

```mermaid
erDiagram
    DIM_PROPERTY ||--o{ FACT_BOOKING : receives
    DIM_GUEST ||--o{ FACT_BOOKING : makes
    DIM_ROOM ||--o{ FACT_BOOKING : categorizes
    DIM_DATE ||--o{ FACT_BOOKING : dates

    DIM_PROPERTY ||--o{ FACT_INVENTORY : maintains
    DIM_ROOM ||--o{ FACT_INVENTORY : categorizes
    DIM_DATE ||--o{ FACT_INVENTORY : dates

    FACT_BOOKING ||--o{ FACT_STAY : generates
    DIM_PROPERTY ||--o{ FACT_STAY : hosts
    DIM_GUEST ||--o{ FACT_STAY : completes
    DIM_ROOM ||--o{ FACT_STAY : categorizes
    DIM_DATE ||--o{ FACT_STAY : check_in
    DIM_DATE ||--o{ FACT_STAY : check_out

    FACT_STAY ||--o{ FACT_REVIEW : receives
    DIM_GUEST ||--o{ FACT_REVIEW : submits
    DIM_PROPERTY ||--o{ FACT_REVIEW : receives
    DIM_DATE ||--o{ FACT_REVIEW : dates
```

## Project Structure

```text
Hotel-Batch-Data-Pipeline/
├── dags/
│   ├── hotel_pipeline_dag.py
│   ├── hotel_backfill_dag.py
│   ├── test_failure_dag.py
│   └── alert_handler.py
├── scripts/
│   ├── generate_data.py
│   ├── etl_pipeline.py
│   ├── incremental_pipeline.py
│   ├── review_api.py
│   ├── extract_api.py
│   ├── api_incremental.py
│   ├── backfill.py
│   ├── full_backfill.py
│   └── performance_test.py
├── sql/
│   ├── schema.sql
│   ├── data_quality.sql
│   ├── transformation.sql
│   ├── load_facts.sql
│   ├── reconciliation.sql
│   ├── incremental_load.sql
│   ├── test_incremental.sql
│   ├── incremental_test_data.sql
│   ├── daily_quality.sql
│   └── adjusted_reconciliation.sql
├── Dockerfile
├── docker-compose.yml
├── requirements.txt
├── .gitignore
└── README.md
```

## Installation and Execution

### 1. Clone the repository

```bash
git clone https://github.com/sridharganapathiraman-beep/Hotel-Batch-Data-Pipeline.git

cd Hotel-Batch-Data-Pipeline
```

### 2. Install Python dependencies

```bash
python -m pip install -r requirements.txt
```

### 3. Configure environment variables

Create a local `.env` file containing the following variables.

```text
POSTGRES_USER=hotel_admin
POSTGRES_PASSWORD=replace_with_secure_password
POSTGRES_DB=hotel_warehouse
```

Never commit actual database credentials to GitHub.

### 4. Create Docker network and PostgreSQL database

```bash
docker network create hotel-network

docker run -d \
  --name hotel-postgres \
  --network hotel-network \
  --env-file .env \
  -p 127.0.0.1:5432:5432 \
  -v hotel_pgdata:/var/lib/postgresql/data \
  postgres:17
```

### 5. Generate synthetic datasets

```bash
python scripts/generate_data.py
```

### 6. Initialize the warehouse

After PostgreSQL is ready, execute the schema.

```bash
docker exec -i hotel-postgres psql \
  -U hotel_admin \
  -d hotel_warehouse \
  -v ON_ERROR_STOP=1 < sql/schema.sql
```

### 7. Start the simulated REST API

```bash
python scripts/review_api.py
```

Keep the API running and open another terminal.

### 8. Execute initial extraction

```bash
python scripts/extract_api.py

python scripts/etl_pipeline.py
```

### 9. Execute transformation and validation

```bash
for file in data_quality transformation load_facts \
reconciliation incremental_load daily_quality \
adjusted_reconciliation; do
    docker exec -i hotel-postgres psql \
      -U hotel_admin \
      -d hotel_warehouse \
      -v ON_ERROR_STOP=1 < "sql/$file.sql" || break
done
```

### 10. Start Docker services

```bash
docker compose build

docker compose run --rm --no-deps \
  --user root --entrypoint bash airflow \
  -c "chown -R airflow:0 /opt/airflow/state"

docker compose up -d
```

### 11. Access service dashboards

| Service | Address |
|---|---|
| Apache Airflow | http://localhost:8080 |
| Mailpit | http://localhost:8025 |
| Local Review API | http://localhost:5000/health |

GitHub Codespaces users can access services through the Ports panel. Keep forwarded ports private.

## Airflow Orchestration

The main pipeline is scheduled to execute daily at 2:00 AM IST while the execution environment is running.

```mermaid
flowchart TD
    A[Check Database] --> B[Extract API Data]
    B --> C[Integrate API Reviews]
    C --> D[Detect New Records]
    D --> E[Incremental ETL]
    E --> F[Data Quality Checks]
    F --> G[Daily Reconciliation]
    G --> H[Verify Pipeline]
```

| Configuration | Value |
|---|---|
| Main DAG | hotel_batch_data_pipeline |
| Scheduled execution | Daily at 02:00 IST |
| Workflow tasks | 8 |
| Automatic retries | 2 |
| Retry interval | 2 minutes |
| Maximum active runs | 1 |
| Backfill DAG | hotel_historical_backfill |
| Failure testing DAG | hotel_failure_test |

## Incremental Loading Strategy

The pipeline maintains source-specific watermarks containing processing timestamps and event identifiers.

New and modified records are detected using these watermarks and processed in dependency order.

PostgreSQL upserts prevent duplicate fact records during repeated execution. Watermark updates and database changes are committed together.

### Incremental Testing Results

| Metric | Result |
|---|---:|
| New records | 414 |
| Updated records | 14 |
| Total incremental records | 428 |
| Rejected records | 0 |
| Pending records after processing | 0 |
| Records processed on repeated execution | 0 |

## Data Quality Report

The initial dataset intentionally contains data quality issues to test validation and quarantine mechanisms.

| Quality Issue | Records |
|---|---:|
| Duplicate guest profiles | 500 |
| Missing room rates | 500 |
| Invalid room rates | 500 |
| Invalid customer ratings | 300 |
| Missing parent bookings | 834 |
| Missing parent stays | 689 |
| **Total quarantined records** | **3,323** |

### Warehouse Validation Results

| Metric | Result |
|---|---:|
| Automated quality checks | 11 |
| Passed checks | 11 |
| Failed checks | 0 |
| Duplicate fact records | 0 |
| Adjusted daily reconciliation checks | 1,537 |
| Adjusted reconciliation checks passed | 1,537 |
| Maximum adjusted difference | 0.0000% |

### Raw and Adjusted Reconciliation

| Dataset | Maximum Raw Difference | Maximum Adjusted Difference |
|---|---:|---:|
| Bookings | 2.2670% | 0.0000% |
| Room Inventory | 0.0000% | 0.0000% |
| Guest Stays | 4.0816% | 0.0000% |
| Customer Reviews | 6.8966% | 0.0000% |

Raw reconciliation differences exceeded the 0.1% target on some dates due to rejected records.

After accounting for documented quarantine exclusions, all 1,537 tested daily comparisons achieved zero unexplained differences.

## Performance Benchmark

A five-times-volume staging benchmark was conducted using PostgreSQL bulk loading and temporary storage.

| Performance Metric | Result |
|---|---:|
| Original data volume | 450,000 |
| Test multiplier | 5× |
| Records processed | 2,250,000 |
| Records verified | 2,250,000 |
| Batch size | 50,000 |
| Total batches | 45 |
| Execution time | 27.91 seconds |
| Throughput | 80,618.98 records/second |
| Staging benchmark | PASS |

### Optimization Techniques

- PostgreSQL COPY bulk loading
- Batch processing
- Database indexing
- Temporary staging tables
- Incremental data processing
- Transaction management
- Idempotent upserts

The benchmark measures repeated staging operations. Full end-to-end seasonal workload testing and partitioning optimization remain future work.

## Operational Runbook

### Monitoring

- Monitor DAG execution through the Airflow dashboard.
- Review individual task execution logs.
- Inspect PostgreSQL monitoring tables.
- Review quarantined records and rejection reasons.
- Check Mailpit for task failure notifications.

### Failure Recovery

1. Identify the failed Airflow task.
2. Review the execution logs.
3. Allow configured automatic retries.
4. Investigate database connectivity and source availability.
5. Correct the underlying issue.
6. Clear or rerun the affected task.
7. Verify reconciliation and quality results.

### Historical Backfill

Execute the following command to reprocess a selected date range.

```bash
python scripts/full_backfill.py \
  --start 2025-01-01 \
  --end 2025-01-07
```

Alternatively, trigger the `hotel_historical_backfill` DAG and select the required dates.

Backfill processing covers the four fact datasets using available dimension records.

### Failure Notification Testing

Trigger the `hotel_failure_test` DAG.

The workflow intentionally fails to demonstrate automatic retries, failure callback execution, PostgreSQL alert logging and email delivery to Mailpit.

### Container Monitoring

```bash
docker ps
docker compose logs --tail=50 airflow
```

### Performance Testing

```bash
python scripts/performance_test.py
```

## Limitations and Future Enhancements

- Synthetic datasets are used for demonstration.
- Currency conversion uses a simulated exchange rate of INR 85 per USD.
- The API currently uses full extraction followed by incremental change detection.
- Mailpit provides simulated email delivery.
- Warehouse reconciliation currently focuses on record counts.
- Initial CSV ingestion and PostgreSQL provisioning require separate execution.
- Continuous scheduling requires an active execution environment.
- Full holiday-demand simulation and partitioning require further testing.

## Author

**Sridhar Ganapathiraman**

Data Engineer Internship in Guwahati (Remote)
Yuva Intern  
15 December 2026 – 09 February 2027