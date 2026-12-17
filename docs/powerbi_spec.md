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

# Power BI spec, Phase 2 (pages 5 and 6)

Same connection and role as Phase 1 (`REPORTER_<ENV>`), plus schema `MART_PHASE2`. All Phase 2 tables are Import.

## 6. Semantic model additions

| Table (MART_PHASE2) | Role | Grain | Key |
|---|---|---|---|
| `FCT_SOURCING_EVENTS` | fact | one sourcing event | `SOURCING_EVENT_ID` |
| `FCT_BIDS` | fact | one bid (event × supplier × round) | `BID_KEY` |
| `FCT_REQUESTS` | fact | one sourcing request | `REQUEST_ID` |
| `FCT_APPROVALS` | fact | one approval step of a contract | `APPROVAL_ID` |

| From (many) | To (one) | Active |
|---|---|---|
| `FCT_SOURCING_EVENTS[AWARD_MONTH]` | `DIM_DATE[DATE_DAY]` | yes (first day of the month) |
| `FCT_SOURCING_EVENTS[CATEGORY_ID]` | `DIM_CATEGORY[CATEGORY_ID]` | yes |
| `FCT_SOURCING_EVENTS[AWARDED_SUPPLIER_KEY]` | `DIM_SUPPLIER[SUPPLIER_KEY]` | yes |
| `FCT_BIDS[SOURCING_EVENT_ID]` | `FCT_SOURCING_EVENTS[SOURCING_EVENT_ID]` | yes (event is the "one" side) |
| `FCT_BIDS[SUPPLIER_KEY]` | `DIM_SUPPLIER[SUPPLIER_KEY]` | no (inactive; use `USERELATIONSHIP` for "bids by supplier", to avoid two paths to `DIM_SUPPLIER`) |
| `FCT_REQUESTS[REQUEST_MONTH]` | `DIM_DATE[DATE_DAY]` | yes |
| `FCT_REQUESTS[CATEGORY_ID]` | `DIM_CATEGORY[CATEGORY_ID]` | yes |
| `FCT_APPROVALS[CONTRACT_ID]` | `DIM_CONTRACT[CONTRACT_ID]` | yes |

`FCT_APPROVALS` has no date relationship: KPI 10 is reported by the month of the **final** approval. The measure works this out per contract; a column relationship would date each step on its own.

## 7. Measures (DAX), Phase 2

```dax
-- KPI 04
Awarded Events =
CALCULATE ( COUNTROWS ( FCT_SOURCING_EVENTS ), FCT_SOURCING_EVENTS[IS_AWARDED] = TRUE () )

Avg Sourcing Cycle Days =
CALCULATE ( AVERAGE ( FCT_SOURCING_EVENTS[CYCLE_DAYS] ), FCT_SOURCING_EVENTS[IS_AWARDED] = TRUE () )

Median Sourcing Cycle Days =
CALCULATE ( MEDIAN ( FCT_SOURCING_EVENTS[CYCLE_DAYS] ), FCT_SOURCING_EVENTS[IS_AWARDED] = TRUE () )

-- KPI 05
Avg Bidders per Event =
CALCULATE ( AVERAGE ( FCT_SOURCING_EVENTS[BIDDER_COUNT] ), FCT_SOURCING_EVENTS[IS_AWARDED] = TRUE () )

Single Bid Events % =
DIVIDE (
    CALCULATE ( [Awarded Events], FCT_SOURCING_EVENTS[IS_SINGLE_BID] = TRUE () ),
    [Awarded Events]
)

Sourcing Savings =
CALCULATE ( SUM ( FCT_SOURCING_EVENTS[SAVINGS_AMOUNT] ), FCT_SOURCING_EVENTS[IS_AWARDED] = TRUE () )

-- KPI 08
Requests = COUNTROWS ( FCT_REQUESTS )

Requests With PO =
CALCULATE ( COUNTROWS ( FCT_REQUESTS ), NOT ISBLANK ( FCT_REQUESTS[FIRST_PO_DATE] ) )

Request To PO Rate % = DIVIDE ( [Requests With PO], [Requests] )

Avg Request To PO Days = AVERAGE ( FCT_REQUESTS[REQUEST_TO_PO_DAYS] )

Median Request To PO Days = MEDIAN ( FCT_REQUESTS[REQUEST_TO_PO_DAYS] )

Awarded Within SLA % =
DIVIDE (
    CALCULATE ( COUNTROWS ( FCT_REQUESTS ), FCT_REQUESTS[IS_AWARDED_WITHIN_SLA] = TRUE () ),
    CALCULATE ( COUNTROWS ( FCT_REQUESTS ), NOT ISBLANK ( FCT_REQUESTS[AWARDED_AT] ) )
)

-- KPI 10: per contract, first to last Approved step, in days (hours / 24, as in dbt)
Avg Approval Lead Days =
AVERAGEX (
    VALUES ( FCT_APPROVALS[CONTRACT_ID] ),
    VAR firstAt = CALCULATE ( MIN ( FCT_APPROVALS[DECIDED_AT] ), FCT_APPROVALS[DECISION] = "Approved" )
    VAR lastAt  = CALCULATE ( MAX ( FCT_APPROVALS[DECIDED_AT] ), FCT_APPROVALS[DECISION] = "Approved" )
    RETURN IF ( NOT ISBLANK ( lastAt ), DATEDIFF ( firstAt, lastAt, HOUR ) / 24 )
)

Approved Contracts =
CALCULATE ( DISTINCTCOUNT ( FCT_APPROVALS[CONTRACT_ID] ), FCT_APPROVALS[DECISION] = "Approved" )
```

## 8. Pages 5 and 6

| Page | Visual | Fields |
|---|---|---|
| 5 Sourcing (KPI 04, 05) | cards | `Awarded Events`, `Avg Sourcing Cycle Days`, `Avg Bidders per Event`, `Single Bid Events %`, `Sourcing Savings` |
| | line chart | axis `DIM_DATE[YEAR_MONTH]`; values `Avg Sourcing Cycle Days`, `Median Sourcing Cycle Days` |
| | bar chart | axis `DIM_CATEGORY[LEVEL1_CATEGORY_NAME]`; values `Avg Bidders per Event`, `Single Bid Events %` |
| | table | `FCT_SOURCING_EVENTS[EVENT_TITLE]`, `EVENT_TYPE`, `BIDDER_COUNT`, `ROUND_COUNT`, `CYCLE_DAYS`, `SAVINGS_PCT`; filter `IS_SINGLE_BID = TRUE` (the events to challenge) |
| 6 Contract process (KPI 08, 10) | cards | `Requests`, `Request To PO Rate %`, `Avg Request To PO Days`, `Awarded Within SLA %`, `Avg Approval Lead Days` |
| | column chart | axis `DIM_DATE[YEAR_MONTH]` (request month); values `Requests`, `Requests With PO` |
| | bar chart | axis `FCT_REQUESTS[BUSINESS_UNIT]`; value `Avg Request To PO Days` |
| | table | `DIM_CONTRACT[CONTRACT_TITLE]`, `Approved Contracts`, `Avg Approval Lead Days` (sorted by lead days) |
| | slicer | `DIM_CATEGORY[LEVEL1_CATEGORY_NAME]` |

## 9. Proving the Phase 2 numbers

| KPI | Check query (from RAW JSON / CSV, not from dbt) |
|---|---|
| 04 Sourcing cycle time | `sql/checks/kpi_04_sourcing_cycle_time.sql` |
| 05 Competition | `sql/checks/kpi_05_competition.sql` |
| 08 Request-to-PO | `sql/checks/kpi_08_request_to_po.sql` |
| 10 Approval lead time | `sql/checks/kpi_10_approval_lead_time.sql` |

`python scripts/kpi_checks.py --env dev` runs all eight checks (Phases 1 and 2).

# Power BI spec, Phase 3 (pages 7 and 8)

Schema `MART_PHASE3`, and one table from schema `STREAM` for the live tile. The REPORTER role reads both.

## 10. Semantic model additions

| Table | Storage mode | Role | Grain | Key |
|---|---|---|---|---|
| `MART_PHASE3.FCT_SAVINGS` | Import | fact | one savings entry | `SAVINGS_ID` |
| `MART_PHASE3.FCT_SUPPLIER_RISK` | Import | fact (a snapshot of today's risk) | one golden supplier | `SUPPLIER_KEY` |
| `STREAM.RISK_CURRENT` | **DirectQuery** | live tile only | one supplier (by VAT), latest event | `VAT_NUMBER` |

This makes the model **composite**: everything is Import except `RISK_CURRENT`. Why: the risk events arrive within about two minutes (Event Hubs Capture 60 s → Snowpipe → task every minute). An hourly or daily Import refresh would hide that. DirectQuery on one small table (one row per supplier) costs one small query per tile refresh. Power BI's automatic page refresh is set to 5 minutes on page 8 only, so the warehouse is not kept awake all day.

| From (many) | To (one) | Active |
|---|---|---|
| `FCT_SAVINGS[SAVINGS_MONTH]` | `DIM_DATE[DATE_DAY]` | yes |
| `FCT_SAVINGS[CATEGORY_ID]` | `DIM_CATEGORY[CATEGORY_ID]` | yes |
| `FCT_SAVINGS[SUPPLIER_KEY]` | `DIM_SUPPLIER[SUPPLIER_KEY]` | yes |
| `FCT_SUPPLIER_RISK[SUPPLIER_KEY]` | `DIM_SUPPLIER[SUPPLIER_KEY]` | yes (one-to-one; filter direction from `DIM_SUPPLIER`) |
| `RISK_CURRENT[VAT_NUMBER]` | `DIM_SUPPLIER[VAT_NUMBER]` | yes (limited relationship: crosses storage modes) |

## 11. Measures (DAX), Phase 3

```dax
-- KPI 06
Reported Savings EUR = SUM ( FCT_SAVINGS[SAVINGS_EUR] )

Validated Savings EUR =
CALCULATE ( [Reported Savings EUR], FCT_SAVINGS[IS_VALIDATED] = TRUE () )

Savings Baseline EUR = SUM ( FCT_SAVINGS[BASELINE_EUR] )

Validated Savings % = DIVIDE ( [Validated Savings EUR], [Savings Baseline EUR] )

Savings Not Yet Validated EUR = [Reported Savings EUR] - [Validated Savings EUR]

Savings With Amount Mismatch =
CALCULATE ( COUNTROWS ( FCT_SAVINGS ), FCT_SAVINGS[HAS_AMOUNT_MISMATCH] = TRUE () )

-- KPI 07 (today's risk applied to all spend, as in the KPI table)
High Risk Spend EUR =
CALCULATE (
    [Total Spend EUR],
    FILTER ( DIM_SUPPLIER, CALCULATE ( MAX ( FCT_SUPPLIER_RISK[IS_HIGH_RISK] ) ) = TRUE () )
)

Spend At Risk % = DIVIDE ( [High Risk Spend EUR], [Total Spend EUR] )

High Risk Suppliers =
CALCULATE ( COUNTROWS ( FCT_SUPPLIER_RISK ), FCT_SUPPLIER_RISK[IS_HIGH_RISK] = TRUE () )

-- KPI 09: the assessment must be valid on the order date, so it is tested line by line
ESG Covered Spend EUR =
SUMX (
    FILTER ( FCT_SPEND, FCT_SPEND[IS_DELETED] = FALSE () ),
    VAR assessed = RELATED ( FCT_SUPPLIER_RISK[ESG_ASSESSED_DATE] )
    VAR due      = RELATED ( FCT_SUPPLIER_RISK[ESG_NEXT_REVIEW_DUE] )
    RETURN IF ( FCT_SPEND[ORDER_DATE] >= assessed && FCT_SPEND[ORDER_DATE] <= due, FCT_SPEND[NET_VALUE_EUR] )
)

ESG Coverage % = DIVIDE ( [ESG Covered Spend EUR], [Total Spend EUR] )

-- Live tile (DirectQuery)
Live High Risk Suppliers =
CALCULATE ( COUNTROWS ( RISK_CURRENT ), RISK_CURRENT[RISK_LEVEL] = "HIGH" )

Last Risk Event At = MAX ( RISK_CURRENT[EVENT_TIME] )
```

`RELATED` from `FCT_SPEND` to `FCT_SUPPLIER_RISK` works because both go through `DIM_SUPPLIER` one-to-one. If the model refuses it, use `LOOKUPVALUE ( FCT_SUPPLIER_RISK[ESG_ASSESSED_DATE], FCT_SUPPLIER_RISK[SUPPLIER_KEY], FCT_SPEND[SUPPLIER_KEY] )`.

## 12. Pages 7 and 8

| Page | Visual | Fields |
|---|---|---|
| 7 Savings (KPI 06) | cards | `Reported Savings EUR`, `Validated Savings EUR`, `Validated Savings %`, `Savings Not Yet Validated EUR` |
| | clustered column | axis `DIM_DATE[YEAR_MONTH]`; values `Reported Savings EUR`, `Validated Savings EUR` |
| | bar chart | axis `DIM_CATEGORY[LEVEL1_CATEGORY_NAME]`; value `Validated Savings EUR` |
| | table | `FCT_SAVINGS[SAVINGS_ID]`, `DIM_SUPPLIER[SUPPLIER_NAME]`, `BASELINE_EUR`, `NEGOTIATED_EUR`, `SAVINGS_EUR`, `IS_VALIDATED`, `HAS_AMOUNT_MISMATCH` (conditional format on the mismatch) |
| 8 Supplier risk (KPI 07, 09) | **live tile** (DirectQuery, page refresh 5 min) | card `Live High Risk Suppliers`, card `Last Risk Event At`; table `RISK_CURRENT[SUPPLIER_NAME]`, `RISK_LEVEL`, `RISK_SCORE`, `EVENT_TYPE`, `EVENT_TIME` sorted by time |
| | cards | `Spend At Risk %`, `High Risk Spend EUR`, `High Risk Suppliers`, `ESG Coverage %` |
| | scatter | x `FCT_SUPPLIER_RISK[FINANCIAL_RISK]`, y `FCT_SUPPLIER_RISK[ECOVADIS_SCORE]`, size `Total Spend EUR`, details `DIM_SUPPLIER[SUPPLIER_NAME]` (top-right = high spend, high risk) |
| | line chart | axis `DIM_DATE[YEAR_MONTH]`; values `Spend At Risk %`, `ESG Coverage %` |

## 13. Proving the Phase 3 numbers

| KPI | Check query |
|---|---|
| 06 Savings | `sql/checks/kpi_06_savings.sql` (from `RAW.REF_SAVINGS` and the RAW Ariba JSON) |
| 07 Spend at risk | `sql/checks/kpi_07_spend_at_risk.sql` (spend from STAGING, ESG from RAW JSON, events from `STREAM.RISK_CURRENT`) |
| 09 ESG coverage | `sql/checks/kpi_09_esg_coverage.sql` |

`python scripts/kpi_checks.py --env dev` runs all 11 checks.

## 14. Row-level security by region

New table `MART_PHASE1.DIM_COMPANY` (Import): `COMPANY_CODE`, `COMPANY_NAME`, `COUNTRY_CODE`, `REGION`. Relationship `FCT_SPEND[COMPANY_CODE]` → `DIM_COMPANY[COMPANY_CODE]` (many-to-one). The same for `FCT_INVOICE_MATCH` and the Phase 3 KPI tables if they are loaded.

A small user → region table is kept in the Power BI service (an Excel file or a Dataverse list owned by the business, not in Snowflake): `USER_REGION[USER_EMAIL]`, `USER_REGION[REGION]`, where region `ALL` means every region.

Roles (Modeling → Manage roles):

| Role | Table | DAX filter |
|---|---|---|
| Regional | `DIM_COMPANY` | `VAR r = LOOKUPVALUE ( USER_REGION[REGION], USER_REGION[USER_EMAIL], USERPRINCIPALNAME () ) RETURN r = "ALL" \|\| DIM_COMPANY[REGION] = r` |

Every user is added to the `Regional` role in the service. A user who is not in `USER_REGION` gets a blank region and sees nothing, which is the same deny-by-default as the Snowflake policy.

Test it in the service with "View as role" and another user's email; the totals per region must match `python scripts/security_checks.py` (EMEA, AMER and APAC add up to the total).

The live risk tile (`RISK_CURRENT`, DirectQuery) has no company code: risk is per supplier, so it is not filtered by region.
