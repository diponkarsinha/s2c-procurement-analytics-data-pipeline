# Phase 3: streaming risk, savings and security

Kept small: one new moving part per step, and anything paid is behind a flag that is off by default. Start only after P2·14 is done.

| Step | What | Check (proof) | Gate |
|---|---|---|---|
| P3·01 | Weekly ESG risk scores (JSON): contract, source generator, landing → raw, RAW table + COPY | the second COPY loads 0 rows; `stg_esg_scores` builds | – |
| P3·02 | Savings tracker (Excel) → typed Parquet by the Airflow task `convert_excel` (openpyxl + pyarrow) | `pytest` on the converter (types and a bad-row case); the Parquet file is in raw | – |
| P3·03 | Event generator script: risk events in payload v1, v2 and v3 (fields renamed and added) | `pytest` checks all three versions against the contract | – |
| P3·04 | Event Hubs Standard, 1 TU, with Capture to the lake (Avro), behind `run_eventhub=false` | plan shows nothing while the flag is off; with it on, the generator sends 100 events and Avro files appear | apply + cost: delete after the test |
| P3·05 | Event Grid BlobCreated → storage queue → Snowflake notification integration → `PIPE_RISK_EVENTS` (`AUTO_INGEST = TRUE`) | `select system$pipe_status('PIPE_RISK_EVENTS')` is running; rows arrive in RAW within minutes | Azure consent for the integration |
| P3·06 | Append-only stream + task (created suspended, then resumed) calling a Snowpark Python procedure that unifies v1/v2/v3 and MERGEs into `CORE.RISK_CURRENT` | sending the same event twice leaves one row; a v1 and a v3 event for one supplier give the latest | – |
| P3·07 | `MART_PHASE3`: `fct_savings`, `fct_supplier_risk`, KPIs 06, 07, 09; risk columns on `dim_supplier` | `dbt build -s marts.phase3` ERROR=0; unit tests pass; check queries match | KPI sign-off |
| P3·08 | Masking: bank details hidden from REPORTER (tag-based policy); row access policy by region | as REPORTER, bank columns show `***`; a region role sees only its rows | – |
| P3·09 | Cost view on ACCOUNT_USAGE (warehouse credits per day, per role) | the view returns rows (they lag a few hours) | – |
| P3·10 | History as Snowflake-managed Iceberg tables on an external volume in the lake | the Iceberg table row count = the source table; files are in the lake | apply (external volume) |
| P3·11 | Private endpoint for the lake; firewall allows Azure services, Snowflake's subnets and Diponkar's IP | a reach from outside is refused; ADF and COPY still work | apply + network change |
| P3·12 | Power BI spec pages 7–8; live risk tile as DirectQuery on `RISK_CURRENT`; RLS by region with `USERPRINCIPALNAME()` | the spec lists every measure and its check query | – |
| P3·13 | Finish: README with the architecture diagram, how to run, costs, issues log summary | README review by Diponkar | – |
| P3·14 | Switch off everything paid (Event Hubs, container, warehouse suspended) | `az resource list` shows only the agreed items; the warehouse is suspended | Diponkar's approval for every delete |
