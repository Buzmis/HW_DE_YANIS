from datetime import datetime, timedelta, timezone

from airflow import DAG
from airflow.models.param import Param
from airflow.operators.bash import BashOperator

with DAG(
    dag_id="shop_pipeline",
    description="CSV -> STG -> dbt ODS -> история товаров",
    start_date=datetime(2026, 11, 1, tzinfo=timezone.utc),
    schedule=None,
    catchup=False,
    max_active_runs=1,
    max_active_tasks=1,
    params={"batch_id": Param("batch_001", type="string", pattern="^batch_[a-z0-9_]+$")},
    tags=["hw2", "shop"],
) as dag:
    steps = ["validate_batch", "load_stg", "check_stg", "run_dbt",
             "update_product_history", "check_ods", "mark_batch_success"]
    previous = None
    for step in steps:
        task = BashOperator(
            task_id=step,
            bash_command='/opt/dbt-venv/bin/python /opt/airflow/src/pipeline.py ' + step + ' --batch-id "$BATCH_ID"',
            env={"BATCH_ID": "{{ params.batch_id }}"},
            append_env=True,
            retries=0 if step in ("validate_batch", "check_stg", "check_ods") else 1,
            retry_delay=timedelta(seconds=15),
            execution_timeout=timedelta(minutes=6),
        )
        if previous is not None:
            previous >> task
        previous = task
