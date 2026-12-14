#!/bin/bash
# Полный ETL: источники -> staging -> звезда -> витрины -> сверка.
# docker compose exec trino bash run_all.sh
set -euo pipefail
cd "$(dirname "$0")"

for script in sql/01_staging.sql sql/02_star.sql sql/03_reports.sql; do
    echo ">>> $script"
    trino --output-format=NULL --file "$script"
done

echo ">>> sql/04_check.sql"
trino --output-format=ALIGNED --file sql/04_check.sql
