# Data contracts, Phase 1

One YAML file per source table: what the sender promises to deliver. `scripts/validate_contracts.py` checks a delivery against it, and `tests/contracts` runs that check on the source repo's sample files in every pull request.

| Field | Meaning |
|---|---|
| `file` | glob under the delivery root (system/table/…) |
| `format` | csv, parquet, xml, json; csv adds `delimiter` and `decimal` |
| `key` | columns that identify one row; must be unique and not empty |
| `columns` | name, `type` (string, integer, decimal, date, timestamp, boolean), `required`, `format` (dates), `allowed` (values), `pii` |
| `freshness` | how often a delivery is expected; used for dbt source freshness |

Breaking the contract (a missing or new column, an empty required value, a value that does not parse, a value outside `allowed`, a duplicate key) is an **error**: the file goes to quarantine. Business rules (for example NETWR = MENGE × NETPR) are not here; they are DQ rules in `docs/dq_rules_phase1.md`, checked in dbt with warn or error severity.

Change a contract only in a pull request, together with the code that reads it.
