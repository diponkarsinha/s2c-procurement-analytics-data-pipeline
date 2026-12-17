"""Per-environment settings for the S2C DAGs. Same code in dev, test and prod; only S2C_ENV changes."""

from __future__ import annotations

import os

ENV = os.environ.get("S2C_ENV", "dev")
REPO = os.environ.get("S2C_REPO", "/opt/s2c")

RESOURCE_GROUP = f"rg-s2c-{ENV}"
FACTORY = f"adf-s2c-{ENV}"
LAKE_ACCOUNT = f"sts2c{ENV}"

# The mock Ariba API exists only where Terraform has run_api = true (dev today).
API_ENABLED = os.environ.get("S2C_API", "off").lower() == "on"

# Airflow connections, created from environment variables (no secrets: Entra ID login).
ADF_CONN_ID = "s2c_adf"
LAKE_CONN_ID = "s2c_lake"
