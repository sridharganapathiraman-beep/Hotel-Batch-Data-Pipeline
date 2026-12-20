#!/usr/bin/env bash

set -euo pipefail

cd "$(dirname "$0")"

echo "========================================"
echo " HOTEL BATCH DATA PIPELINE"
echo " Automated Environment Setup"
echo "========================================"

# 1. Verify Docker availability
echo "Checking Docker..."

for i in {1..60}; do
    if docker info >/dev/null 2>&1; then
        break
    fi
    sleep 2
done

docker info >/dev/null
docker compose version

# 2. Create project directories
echo "Creating project directories..."

mkdir -p data/raw
mkdir -p data/processed
mkdir -p logs reports tests
mkdir -p airflow/logs airflow/config

# 3. Install Python dependencies
echo "Installing Python dependencies..."

python3 -m venv .venv
source .venv/bin/activate

python -m pip install -r requirements.txt

# 4. Generate secure database credentials
if [ ! -f .env ]; then

    echo "Generating database credentials..."

    (
        umask 077
        echo "POSTGRES_USER=hotel_admin"
        echo "POSTGRES_PASSWORD=$(openssl rand -hex 16)"
        echo "POSTGRES_DB=hotel_warehouse"
    ) > .env

fi

# 5. Create Docker network
echo "Configuring Docker network..."

docker network inspect hotel-network \
    >/dev/null 2>&1 || \
    docker network create hotel-network

# 6. Initialize PostgreSQL
echo "Starting PostgreSQL..."

if ! docker container inspect hotel-postgres \
    >/dev/null 2>&1; then

    docker run -d \
        --name hotel-postgres \
        --network hotel-network \
        --env-file .env \
        --restart unless-stopped \
        -p 127.0.0.1:5432:5432 \
        -v hotel_pgdata:/var/lib/postgresql/data \
        postgres:17

else
    docker start hotel-postgres
fi

# 7. Wait for PostgreSQL
echo "Waiting for database readiness..."

for i in {1..60}; do

    if docker exec hotel-postgres \
        pg_isready -U hotel_admin \
        -d hotel_warehouse >/dev/null 2>&1; then
        break
    fi

    sleep 2
done

docker exec hotel-postgres \
    pg_isready -U hotel_admin -d hotel_warehouse

# 8. Define SQL execution function
run_sql() {

    echo "Executing $1"

    docker exec -i hotel-postgres \
        psql -U hotel_admin \
        -d hotel_warehouse \
        -v ON_ERROR_STOP=1 < "$1"
}

# 9. Check existing warehouse
EXISTING=$(docker exec hotel-postgres \
    psql -U hotel_admin -d hotel_warehouse \
    -Atc "SELECT to_regclass('warehouse.fact_booking')
    IS NOT NULL;")

# 10. Generate source datasets
if [ ! -f data/raw/reviews.json ]; then

    echo "Generating synthetic datasets..."

    python scripts/generate_data.py

fi

# 11. Build application containers
echo "Building Docker services..."

docker compose build

# 12. Start REST API and Mailpit
echo "Starting REST API and Mailpit..."

docker compose up -d review-api mailpit

# 13. Wait for REST API
echo "Waiting for REST API..."

for i in {1..60}; do

    if docker compose exec -T review-api \
        python -c \
        "import requests; requests.get(
        'http://127.0.0.1:5000/health',
        timeout=5).raise_for_status()" \
        >/dev/null 2>&1; then
        break
    fi

    sleep 2
done

# 14. Initialize a new warehouse
if [ "$EXISTING" = "f" ]; then

    echo "Initializing data warehouse..."

    run_sql sql/schema.sql

    echo "Extracting REST API records..."

    docker compose exec -T review-api \
        python -c '
import requests
import json

reviews = []
page = 1

while True:
    response = requests.get(
        "http://127.0.0.1:5000/api/reviews",
        params={"page": page, "limit": 5000},
        timeout=30
    )
    response.raise_for_status()
    result = response.json()
    records = result["data"]

    if not records:
        break

    reviews.extend(records)

    if len(reviews) >= result["total_records"]:
        break

    page += 1

if len(reviews) != result["total_records"]:
    raise ValueError("Incomplete API extraction")

print(json.dumps(reviews))
' > data/raw/api_reviews.json

    echo "Executing initial ETL pipeline..."

    python scripts/etl_pipeline.py

    run_sql sql/data_quality.sql
    run_sql sql/transformation.sql
    run_sql sql/load_facts.sql
    run_sql sql/reconciliation.sql
    run_sql sql/incremental_load.sql
    run_sql sql/daily_quality.sql
    run_sql sql/adjusted_reconciliation.sql

else

    echo "Existing warehouse detected."
    echo "Skipping initial warehouse loading."

fi

# 15. Configure Airflow storage permissions
echo "Configuring Airflow permissions..."

docker compose run --rm --no-deps \
    --user root \
    --entrypoint bash airflow \
    -c "chown -R airflow:0 /opt/airflow/state"

# Allow Airflow to update the API snapshot
docker compose run --rm --no-deps \
    --user root \
    --entrypoint bash airflow \
    -c "chgrp 0 /opt/airflow/data/raw/api_reviews.json \
    && chmod g+rw /opt/airflow/data/raw/api_reviews.json"

# 16. Start Airflow
echo "Starting Apache Airflow..."

docker compose up -d airflow

# 17. Display container status
docker compose ps

echo "========================================"
echo " SETUP COMMANDS COMPLETED"
echo "========================================"
echo "Airflow dashboard : Port 8080"
echo "Mailpit inbox     : Port 8025"
echo "PostgreSQL        : Port 5432"
echo "Open the Codespaces Ports panel."
echo "Allow Airflow time to initialize."
echo "========================================"