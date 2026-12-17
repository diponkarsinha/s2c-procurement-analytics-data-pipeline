# Power BI spec, Phase 1

The report is built later in Power BI Desktop (Windows) or the Power BI service. This file is the
full design, so the report can be built without guessing, and every number can be proven in
Snowflake first with the check queries in `sql/checks/`.

## 1. Connection

| Setting | Value |
|---|---|
| Connector | Snowflake (Get data → Snowflake) |
| Server | `<account identifier>.snowflakecomputing.com` (from the team password store, never in this repo) |
| Warehouse | `WH_S2C_XS` |
| Role | `REPORTER_PROD` (test the model first with `REPORTER_DEV` on `S2C_DEV`) |
| Database / schema | `S2C` / `MART_PHASE1` |
| Storage mode | Import for every table (Phase 3 adds one DirectQuery table for live risk) |

`REPORTER_<ENV>` can read `MART_PHASE1` only: SELECT on each model (dbt `grants`) and USAGE on
the schema (post-hook). It cannot read `CORE`, `STAGING` or `AUDIT`, and it never sees bank
details: the `DIM_SUPPLIER` view in `MART_PHASE1` leaves out IBAN and bank data.

Login: no Power BI user exists yet. At go-live a user `SVC_POWERBI` (TYPE = SERVICE, role
`REPORTER_PROD`) is added in `infra/snowflake/`; the authentication method is chosen then from
what the Power BI Snowflake connector supports at that time.

## 2. Semantic model (star schema)

Facts in the middle, dimensions around them. All relationships are many-to-one, single direction
(dimension filters fact).

| Table (MART_PHASE1) | Role | Grain | Key |
|---|---|---|---|
| `FCT_SPEND` | fact | one PO line | `PO_LINE_KEY` |
| `FCT_INVOICE_MATCH` | fact | one invoiced PO line | `PO_LINE_KEY` |
| `DIM_DATE` | dimension, **marked as date table** on `DATE_DAY` | one day 2024–2028 | `DATE_DAY` |
| `DIM_SUPPLIER` | dimension (golden supplier by VAT) | one supplier | `SUPPLIER_KEY` |
| `DIM_CATEGORY` | dimension (level 1 and 2 flattened, plus Unmapped) | one category | `CATEGORY_ID` |
| `DIM_COST_CENTER` | dimension (plus Unknown) | one cost center | `COST_CENTER_ID` |
| `DIM_CONTRACT` | dimension | one contract | `CONTRACT_ID` |
| `DQ_RESULTS` | standalone (page 4) | one test per run | `RUN_ID`, `TEST_NAME` |
| `PO_LINES_QUARANTINE` | standalone (page 4) | one quarantined PO line | `PO_LINE_KEY` |
| `CONTRACTS_QUARANTINE` | standalone (page 4) | one quarantined contract | `CONTRACT_ID` |

| From (many) | To (one) | Active |
|---|---|---|
| `FCT_SPEND[ORDER_DATE]` | `DIM_DATE[DATE_DAY]` | yes |
| `FCT_SPEND[SUPPLIER_KEY]` | `DIM_SUPPLIER[SUPPLIER_KEY]` | yes |
| `FCT_SPEND[CATEGORY_ID]` | `DIM_CATEGORY[CATEGORY_ID]` | yes |
| `FCT_SPEND[COST_CENTER_ID]` | `DIM_COST_CENTER[COST_CENTER_ID]` | yes |
| `FCT_SPEND[CONTRACT_ID]` | `DIM_CONTRACT[CONTRACT_ID]` | yes |
| `FCT_INVOICE_MATCH[INVOICE_MONTH]` | `DIM_DATE[DATE_DAY]` | yes (first day of the month) |
| `FCT_INVOICE_MATCH[SUPPLIER_KEY]` | `DIM_SUPPLIER[SUPPLIER_KEY]` | yes |

The four `KPI_*` tables are **not** loaded. They are pre-aggregated by month × company code and
cannot be sliced by supplier or category; the measures below compute the same numbers from the
facts, and the KPI tables are what the check queries prove against.

Hide in report view: all key columns, `LOADED_AT`, `BUILT_AT`, `DQ_FLAGS` (use `HAS_DQ_WARNING`).

**Incremental refresh** on `FCT_SPEND`: parameters `RangeStart` / `RangeEnd` filter `ORDER_DATE`
(the filter folds to Snowflake); store 3 years, refresh the last 2 months. Two months, not one,
because dbt re-prices lines whose FX rate arrived late.

## 3. Measures (DAX)

Deleted PO lines are in `FCT_SPEND` (flag `IS_DELETED`) and are left out of every spend measure,
as in `docs/kpi_definitions.md`.

```dax
Total Spend EUR =
CALCULATE ( SUM ( FCT_SPEND[NET_VALUE_EUR] ), FCT_SPEND[IS_DELETED] = FALSE () )

-- KPI 01
Contract Spend EUR =
CALCULATE ( [Total Spend EUR], FCT_SPEND[IS_ON_VALID_CONTRACT] = TRUE () )

Spend Under Contract % =
DIVIDE ( [Contract Spend EUR], [Total Spend EUR] )

-- KPI 02
Maverick Spend EUR =
CALCULATE ( [Total Spend EUR], FCT_SPEND[IS_MAVERICK] = TRUE () )

Maverick Spend % =
DIVIDE ( [Maverick Spend EUR], [Total Spend EUR] )

Maverick Lines =
CALCULATE (
    COUNTROWS ( FCT_SPEND ),
    FCT_SPEND[IS_MAVERICK] = TRUE (),
    FCT_SPEND[IS_DELETED] = FALSE ()
)

-- KPI 03 (positive = paid more than the contract price)
Price Variance EUR =
CALCULATE ( SUM ( FCT_SPEND[PRICE_VARIANCE_EUR] ), FCT_SPEND[IS_DELETED] = FALSE () )

Compared Spend EUR =
CALCULATE ( [Total Spend EUR], NOT ISBLANK ( FCT_SPEND[PRICE_VARIANCE_EUR] ) )

Price Variance % =
DIVIDE ( [Price Variance EUR], [Compared Spend EUR] )

-- KPI 11
Invoiced PO Lines =
CALCULATE ( COUNTROWS ( FCT_INVOICE_MATCH ), NOT ISBLANK ( FCT_INVOICE_MATCH[COMPANY_CODE] ) )

Matched Lines =
CALCULATE ( [Invoiced PO Lines], FCT_INVOICE_MATCH[MATCH_STATUS] = "MATCHED" )

PO Invoice Match % =
DIVIDE ( [Matched Lines], [Invoiced PO Lines] )

-- Time intelligence (needs DIM_DATE marked as the date table)
Spend YTD EUR =
TOTALYTD ( [Total Spend EUR], DIM_DATE[DATE_DAY] )

Spend Prior Year EUR =
CALCULATE ( [Total Spend EUR], SAMEPERIODLASTYEAR ( DIM_DATE[DATE_DAY] ) )

Spend YoY % =
DIVIDE ( [Total Spend EUR] - [Spend Prior Year EUR], [Spend Prior Year EUR] )

-- Data quality (page 4)
DQ Tests Failed =
CALCULATE ( COUNTROWS ( DQ_RESULTS ), DQ_RESULTS[STATUS] IN { "fail", "error" } )

DQ Warnings =
CALCULATE ( COUNTROWS ( DQ_RESULTS ), DQ_RESULTS[STATUS] = "warn" )

Quarantined PO Lines =
COUNTROWS ( PO_LINES_QUARANTINE )

Quarantined Contracts =
COUNTROWS ( CONTRACTS_QUARANTINE )

Lines With Warning =
CALCULATE ( COUNTROWS ( FCT_SPEND ), FCT_SPEND[HAS_DQ_WARNING] = TRUE () )
```

`DIVIDE` returns blank where Snowflake's `DIV0` returns 0; a month with no spend shows empty in
Power BI and 0 in the KPI table. That is the only expected difference.

## 4. Pages

| Page | Visual | Fields |
|---|---|---|
| 1 Spend overview | cards | `Total Spend EUR`, `Spend YTD EUR`, `Spend YoY %` |
| | line chart | axis `DIM_DATE[YEAR_MONTH]`; values `Total Spend EUR`, `Spend Prior Year EUR` |
| | bar chart | axis `DIM_CATEGORY[LEVEL1_CATEGORY_NAME]`; value `Total Spend EUR` |
| | table, top 10 | `DIM_SUPPLIER[SUPPLIER_NAME]`, `DIM_SUPPLIER[COUNTRY_CODE]`, `Total Spend EUR`, `Spend Under Contract %` |
| | slicers | `DIM_DATE[YEAR]`, `FCT_SPEND[COMPANY_CODE]`, `DIM_COST_CENTER[BUSINESS_UNIT]` |
| 2 Contract compliance (KPI 01, 02) | cards | `Spend Under Contract %`, `Maverick Spend %`, `Maverick Spend EUR` |
| | line chart | axis `DIM_DATE[YEAR_MONTH]`; values `Spend Under Contract %`, `Maverick Spend %` |
| | matrix | rows `DIM_CATEGORY[LEVEL1_CATEGORY_NAME]` → `LEVEL2_CATEGORY_NAME`; values `Total Spend EUR`, `Contract Spend EUR`, `Maverick Spend EUR`, `Maverick Lines` |
| | table | `DIM_SUPPLIER[SUPPLIER_NAME]`, `Maverick Spend EUR`, `Maverick Lines` (sorted by spend) |
| 3 Price variance (KPI 03) | cards | `Price Variance EUR`, `Price Variance %`, `Compared Spend EUR` |
| | column chart | axis `DIM_DATE[YEAR_MONTH]`; value `Price Variance EUR` |
| | table | `DIM_CONTRACT[CONTRACT_TITLE]`, `DIM_SUPPLIER[SUPPLIER_NAME]`, `Price Variance EUR`, `Price Variance %` |
| 4 Data quality + PO-invoice match (KPI 11) | cards | `PO Invoice Match %`, `Quarantined PO Lines`, `Quarantined Contracts`, `DQ Tests Failed`, `DQ Warnings` |
| | stacked bar | axis `FCT_INVOICE_MATCH[MATCH_STATUS]`; value `Invoiced PO Lines` |
| | table | `DQ_RESULTS[RULE_ID]`, `SEVERITY`, `STATUS`, `FAILED_ROWS`, `REASON`, `CHECKED_AT` (filter: latest `RUN_ID`) |
| | table | `PO_LINES_QUARANTINE[RULE_ID]`, `REASON`, count of `PO_LINE_KEY` |
| | table | `CONTRACTS_QUARANTINE[CONTRACT_ID]`, `RULE_ID`, `REASON` |

Every page also gets a text box with "Data as of" = max `FCT_SPEND[LOADED_AT]`.

## 5. Proving the numbers without Power BI

Each KPI has a check query that recomputes it from `STAGING` by a different route (FX by
`ASOF JOIN` on published rates, suppliers by VAT, contracts straight from the Ariba rows) and
compares it with the mart, one row per month × company code, status `OK` or `DIFF`:

| KPI | Check query |
|---|---|
| 01 Spend under contract | `sql/checks/kpi_01_spend_under_contract.sql` |
| 02 Maverick spend | `sql/checks/kpi_02_maverick_spend.sql` |
| 03 Price variance | `sql/checks/kpi_03_price_variance.sql` |
| 11 PO-to-invoice match | `sql/checks/kpi_11_po_invoice_match.sql` |

Run them all: `python scripts/kpi_checks.py --env dev`. It exits 1 on any `DIFF` and on an empty
result. The report is accepted when a card in Power BI, filtered to one month and company code,
shows the `mart_*` value of the matching check row.
