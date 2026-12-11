FROM apache/airflow:2.11.0-python3.11@sha256:6126ada380e94b4c0442fe72fee20d1d59e1ad10ff14398c4b75a606646ad26e
USER root
RUN python -m venv /opt/dbt-venv
COPY requirements.lock.txt /tmp/dbt-requirements.txt
RUN /opt/dbt-venv/bin/pip install --no-cache-dir -r /tmp/dbt-requirements.txt && /opt/dbt-venv/bin/pip check
RUN apt-get update && apt-get install -y --no-install-recommends git \
    && rm -rf /var/lib/apt/lists/*
USER airflow
