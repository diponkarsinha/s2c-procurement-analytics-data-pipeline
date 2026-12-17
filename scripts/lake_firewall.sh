#!/usr/bin/env bash
# Open or close the lake firewall for this machine's public IP (the codespace running Airflow, or a
# GitHub runner). Needed only when lake_firewall = true in infra/azure/envs/<env>.tfvars.
# Usage: scripts/lake_firewall.sh open|close <env>
# Needs: az login as an identity that may write the storage account (the owner, or the delivery
# identity with Storage Account Contributor on the lake from network.tf).
set -euo pipefail

ACTION="${1:?open or close}"
ENV="${2:?dev, test or prod}"
ACCOUNT="sts2c${ENV}"
RG="rg-s2c-${ENV}"
IP=$(curl -fsS --retry 3 https://api.ipify.org)

case "$ACTION" in
  open)
    az storage account network-rule add -g "$RG" --account-name "$ACCOUNT" --ip-address "$IP" -o none
    # The rule takes effect within about a minute; until then the data plane answers 403.
    echo "lake firewall opened on $ACCOUNT for this machine"
    ;;
  close)
    az storage account network-rule remove -g "$RG" --account-name "$ACCOUNT" --ip-address "$IP" -o none
    echo "lake firewall closed on $ACCOUNT for this machine"
    ;;
  *) echo "unknown action: $ACTION" >&2; exit 2 ;;
esac
