# syntax=docker/dockerfile:1.7
# Airflow for S2C: pinned Airflow, providers from the official constraints, dbt in its own venv.
ARG AIRFLOW_VERSION=3.4.1
ARG PYTHON_VERSION=3.12

FROM apache/airflow:slim-${AIRFLOW_VERSION}-python${PYTHON_VERSION} AS base
ARG AIRFLOW_VERSION
ARG PYTHON_VERSION
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir "apache-airflow==${AIRFLOW_VERSION}" -r /tmp/requirements.txt \
      --constraint "https://raw.githubusercontent.com/apache/airflow/constraints-${AIRFLOW_VERSION}/constraints-${PYTHON_VERSION}.txt"

# dbt in a separate virtualenv (owned by the airflow user, no root at runtime).
COPY requirements-dbt.txt /tmp/requirements-dbt.txt
RUN python -m venv /opt/airflow/dbt-venv \
 && /opt/airflow/dbt-venv/bin/pip install --no-cache-dir -r /tmp/requirements-dbt.txt

# dbt packages (dbt_utils, dbt_expectations) installed at build time from the pinned package-lock.yml,
# so a DAG run never downloads them. The build context "dbt" is ../dbt (docker-compose.yml); rebuild
# the image after a change to packages.yml.
COPY --chown=airflow:0 --from=dbt packages.yml package-lock.yml dbt_project.yml /tmp/dbt-deps/
ENV DBT_PACKAGES_DIR=/opt/airflow/dbt_packages
RUN cd /tmp/dbt-deps && /opt/airflow/dbt-venv/bin/dbt deps && rm -rf /tmp/dbt-deps

# ---- prod (Azure Container Instances): managed identity, no Azure CLI needed ----
FROM base AS prod

# ---- dev (codespace): Azure CLI so DefaultAzureCredential can use the mounted `az login` ----
FROM base AS dev
RUN python -m venv /opt/airflow/az-venv \
 && /opt/airflow/az-venv/bin/pip install --no-cache-dir azure-cli==2.94.1
ENV PATH="${PATH}:/opt/airflow/az-venv/bin"
