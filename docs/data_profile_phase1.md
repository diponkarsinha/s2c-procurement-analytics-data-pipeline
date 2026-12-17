# Data profile, Phase 1 sources

Made by `scripts/profile_sources.py` (DuckDB) on the initial delivery in the source repo. Re-run it after a source changes; do not edit by hand.

## Findings

- po_items.MATKL: 3 rows with no match in categories.sap_material_group
- invoices.EBELN: 5 rows with no match in po_items.EBELN

## Business-rule checks

| check | rows |
|---|---|
| po_items: NETWR differs from MENGE × NETPR / PEINH by more than 0.05 | 4 |
| po_items: decimal comma values that do not parse as numbers | 0 |
| po_items: lines marked deleted (LOEKZ not blank) | 20 |
| po_items: negative or zero quantity | 0 |
| invoices: credit notes (SHKZG = H) | 20 |
| invoices: reversed documents (STBLG set) | 5 |
| invoices: posting date before document date | 0 |
| suppliers: VAT number blank | 0 |
| suppliers: one VAT number on several LIFNR (golden record needed) | 8 |
| suppliers: blocked (SPERR set) | 6 |
| contracts: end date before start date | 3 |
| contracts: VAT not found in SAP suppliers | 4 |
| po_items: currency with no FX rate | 0 |
| po_items: order month with no FX rate for its currency | 14 |

## po_items

File: `sap_po_items_ekpo_20261031.csv (416462 bytes)`

### 1. Look (first 3 rows)

| EBELN | EBELP | BUKRS | LIFNR | BEDAT | MATKL | TXZ01 | MENGE | MEINS | NETPR | PEINH | NETWR | WAERS | KOSTL | KONNR | LOEKZ | AEDAT |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 4500000045 | 00010 | 2000 | 0000100175 | 20260101 | LB-CON | Lab consumables | 388,000 | BOX | 25,99 | 1 | 10084,12 | CHF | 0000007100 |  |  | 20260101 |
| 4500000048 | 00010 | 5000 | 0000100163 | 20260101 | PS-CON | Management consulting | 3,000 | DAY | 1549,93 | 1 | 4649,79 | USD | 0000013100 |  |  | 20260102 |
| 4500000330 | 00010 | 2000 | 0000100106 | 20260101 | RM-API | Active pharmaceutical ingredients | 2,000 | KG | 2842,91 | 1 | 5685,82 | INR | 0000008100 |  |  | 20260101 |

### 2. Types (as read)

| column_name | column_type |
|---|---|
| EBELN | VARCHAR |
| EBELP | VARCHAR |
| BUKRS | VARCHAR |
| LIFNR | VARCHAR |
| BEDAT | VARCHAR |
| MATKL | VARCHAR |
| TXZ01 | VARCHAR |
| MENGE | VARCHAR |
| MEINS | VARCHAR |
| NETPR | VARCHAR |
| PEINH | VARCHAR |
| NETWR | VARCHAR |
| WAERS | VARCHAR |
| KOSTL | VARCHAR |
| KONNR | VARCHAR |
| LOEKZ | VARCHAR |
| AEDAT | VARCHAR |

### 3. Size

3244 rows, 17 columns.

### 4. Summary

| column_name | approx_unique | min | max | null_percentage |
|---|---|---|---|---|
| EBELN | 1499 | 4500000001 | 4500001507 | 0.00 |
| EBELP | 4 | 00010 | 00040 | 0.00 |
| BUKRS | 5 | 1000 | 5000 | 0.00 |
| LIFNR | 213 | 0000100001 | 0000100208 | 0.00 |
| BEDAT | 306 | 20260101 | 20261030 | 0.00 |
| MATKL | 16 | CL-CRO | ZZ-MISC | 0.00 |
| TXZ01 | 24 | Active pharmaceutical ingredients | Software licences    | 0.00 |
| MENGE | 1166 | 1,000 | 999,000 | 0.00 |
| MEINS | 9 | BOX | SRV | 0.00 |
| NETPR | 2517 | 0,05 | 9995,95 | 0.00 |
| PEINH | 1 | 1 | 1 | 0.00 |
| NETWR | 3162 | 10006,37 | 99959,50 | 0.00 |
| WAERS | 6 | CHF | USD | 0.00 |
| KOSTL | 20 | 0000001100 | 0000020100 | 0.00 |
| KONNR | 169 | CW1000002 | CW1000263 | 74.69 |
| LOEKZ | 1 | L | L | 99.38 |
| AEDAT | 316 | 20260101 | 20261102 | 0.00 |

### 5. Key

Key `(EBELN, EBELP)`: 3244 distinct of 3244 rows.

### 6. Duplicates

Fully identical rows: 0. Keys seen more than once:

none

### 7. Nulls and blanks

| column | empty | share |
|---|---|---|
| KONNR | 2423 | 74.7% |
| LOEKZ | 3224 | 99.4% |

### 8. Dates

| column | min | max | unparseable |
|---|---|---|---|
| BEDAT | 2026-01-01 00:00:00 | 2026-10-30 00:00:00 | 0 |
| AEDAT | 2026-01-01 00:00:00 | 2026-11-02 00:00:00 | 0 |

### 9. Values

`BUKRS`:

| value | n |
|---|---|
| 1000 | 683 |
| 2000 | 682 |
| 4000 | 659 |
| 3000 | 616 |
| 5000 | 604 |

`MEINS`:

| value | n |
|---|---|
| EA | 1011 |
| KG | 420 |
| LIC | 280 |
| SHP | 279 |
| DAY | 267 |
| BOX | 249 |
| HR | 247 |
| MS | 246 |
| SRV | 245 |

`WAERS`:

| value | n |
|---|---|
| EUR | 1897 |
| USD | 502 |
| CHF | 318 |
| GBP | 183 |
| INR | 182 |
| CNY | 162 |

`LOEKZ`:

| value | n |
|---|---|
|  | 3224 |
| L | 20 |

`MATKL`:

| value | n |
|---|---|
| LB-EQP | 284 |
| IT-HW | 281 |
| IT-SWL | 280 |
| LG-CCF | 278 |
| PS-CON | 267 |
| LB-CON | 249 |
| CL-CRO | 246 |
| PS-LEG | 245 |
| FM-CLN | 245 |
| RM-API | 229 |
| PK-SEC | 223 |
| PK-PRI | 220 |
| RM-EXC | 191 |
| ZZ-MISC | 3 |
| PK-LFL | 2 |

### 10. Links

- `LIFNR` → `suppliers.LIFNR`: 0 rows (0 distinct values) with no match.
- `KOSTL` → `cost_centers.kostl`: 0 rows (0 distinct values) with no match.
- `MATKL` → `categories.sap_material_group`: 3 rows (1 distinct values) with no match.

## invoices

File: `sap_invoices_rseg_20261031.parquet (84144 bytes)`

### 1. Look (first 3 rows)

| BELNR | GJAHR | BUZEI | BLDAT | BUDAT | CPUDT | LIFNR | EBELN | EBELP | MENGE | WRBTR | WAERS | SHKZG | XBLNR | STBLG |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 5100000001 | 2026 | 1 | 2026-05-31 | 2026-06-02 | 2026-06-02 | 0000100126 | 4500000675 | 00010 | 634.0 | 122894.56 | USD | S | INV-23661 |  |
| 5100000001 | 2026 | 2 | 2026-05-31 | 2026-06-02 | 2026-06-02 | 0000100126 | 4500000675 | 00020 | 15.0 | 152437.2 | USD | S | INV-23503 |  |
| 5100000002 | 2026 | 1 | 2026-04-27 | 2026-04-29 | 2026-04-29 | 0000100191 | 4500000713 | 00030 | 28.0 | 86686.04 | EUR | S | INV-66725 |  |

### 2. Types (as read)

| column_name | column_type |
|---|---|
| BELNR | VARCHAR |
| GJAHR | INTEGER |
| BUZEI | INTEGER |
| BLDAT | DATE |
| BUDAT | DATE |
| CPUDT | DATE |
| LIFNR | VARCHAR |
| EBELN | VARCHAR |
| EBELP | VARCHAR |
| MENGE | DOUBLE |
| WRBTR | DOUBLE |
| WAERS | VARCHAR |
| SHKZG | VARCHAR |
| XBLNR | VARCHAR |
| STBLG | VARCHAR |

### 3. Size

2451 rows, 15 columns.

### 4. Summary

| column_name | approx_unique | min | max | null_percentage |
|---|---|---|---|---|
| BELNR | 1244 | 5100000001 | 5100001301 | 0.00 |
| GJAHR | 1 | 2026 | 2026 | 0.00 |
| BUZEI | 4 | 1 | 4 | 0.00 |
| BLDAT | 289 | 2026-01-07 | 2026-10-31 | 0.00 |
| BUDAT | 288 | 2026-01-07 | 2026-11-03 | 0.00 |
| CPUDT | 288 | 2026-01-07 | 2026-11-03 | 0.00 |
| LIFNR | 210 | 0000100001 | 0000100208 | 0.00 |
| EBELN | 1293 | 4500000001 | 4590008924 | 0.00 |
| EBELP | 4 | 00010 | 00040 | 0.00 |
| MENGE | 933 | -727.0 | 2000.0 | 0.00 |
| WRBTR | 2393 | -276941.88 | 2349731.2 | 0.00 |
| WAERS | 6 | CHF | USD | 0.00 |
| SHKZG | 2 | H | S | 0.00 |
| XBLNR | 2418 | CM-INV-13222 | INV-99813 | 0.00 |
| STBLG | 5 | 5100000186 | 5100000565 | 99.80 |

### 5. Key

Key `(BELNR, GJAHR, BUZEI)`: 2451 distinct of 2451 rows.

### 6. Duplicates

Fully identical rows: 0. Keys seen more than once:

none

### 7. Nulls and blanks

| column | empty | share |
|---|---|---|
| STBLG | 2446 | 99.8% |

### 8. Dates

| column | min | max | unparseable |
|---|---|---|---|
| BLDAT | 2026-01-07 00:00:00 | 2026-10-31 00:00:00 | 0 |
| BUDAT | 2026-01-07 00:00:00 | 2026-11-03 00:00:00 | 0 |

### 9. Values

`WAERS`:

| value | n |
|---|---|
| EUR | 1431 |
| USD | 378 |
| CHF | 249 |
| INR | 143 |
| GBP | 134 |
| CNY | 116 |

`SHKZG`:

| value | n |
|---|---|
| S | 2431 |
| H | 20 |

### 10. Links

- `LIFNR` → `suppliers.LIFNR`: 0 rows (0 distinct values) with no match.
- `EBELN` → `po_items.EBELN`: 5 rows (5 distinct values) with no match.

## suppliers

File: `sap_suppliers_cremas_20261031.xml (118538 bytes)`

### 1. Look (first 3 rows)

| LIFNR | NAME1 | LAND1 | ORT01 | STCEG | KTOKK | SPERR | ERDAT | UPDAT | BANKS | BANKL | IBAN | DOCNUM |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 0000100001 | Northstar Clinical Services BV | NL | Leiden | NL883543540 | KRED |  | 20240119 | 20250503 | NL | 60806024 | NL789765045239749496 | 0000000000000001 |
| 0000100002 | Brightpath Pharma Supplies Inc | US | New Brunswick | US856528252 | KRED |  | 20210622 | 20211111 | US | 48840994 | US153052726624652697 | 0000000000000002 |
| 0000100003 | Clearwater Logistics AG | CH | Zurich | CH586845604 | KRED |  | 20190406 | 20260522 | CH | 57683626 | CH564334291184661225 | 0000000000000003 |

### 2. Types (as read)

| column_name | column_type |
|---|---|
| LIFNR | VARCHAR |
| NAME1 | VARCHAR |
| LAND1 | VARCHAR |
| ORT01 | VARCHAR |
| STCEG | VARCHAR |
| KTOKK | VARCHAR |
| SPERR | VARCHAR |
| ERDAT | VARCHAR |
| UPDAT | VARCHAR |
| BANKS | VARCHAR |
| BANKL | VARCHAR |
| IBAN | VARCHAR |
| DOCNUM | VARCHAR |

### 3. Size

208 rows, 13 columns.

### 4. Summary

| column_name | approx_unique | min | max | null_percentage |
|---|---|---|---|---|
| LIFNR | 214 | 0000100001 | 0000100208 | 0.00 |
| NAME1 | 214 | Alpine Biotech Co Ltd | Zenith Travel NV | 0.00 |
| LAND1 | 10 | BE | US | 0.00 |
| ORT01 | 34 |  | Zurich | 0.00 |
| STCEG | 196 | BE179661615 | US991990632 | 0.00 |
| KTOKK | 1 | KRED | KRED | 0.00 |
| SPERR | 2 |  | X | 0.00 |
| ERDAT | 206 | 20150111 | 20260622 | 0.00 |
| UPDAT | 202 | 20160915 | 20261030 | 0.00 |
| BANKS | 10 | BE | US | 0.00 |
| BANKL | 199 | 10154493 | 99943797 | 0.00 |
| IBAN | 198 | BE299690365939702703 | US939251248255300129 | 0.00 |
| DOCNUM | 211 | 0000000000000001 | 0000000000000208 | 0.00 |

### 5. Key

Key `(LIFNR)`: 208 distinct of 208 rows.

### 6. Duplicates

Fully identical rows: 0. Keys seen more than once:

none

### 7. Nulls and blanks

| column | empty | share |
|---|---|---|
| ORT01 | 20 | 9.6% |
| SPERR | 202 | 97.1% |

### 8. Dates

| column | min | max | unparseable |
|---|---|---|---|
| ERDAT | 2015-01-11 00:00:00 | 2026-06-22 00:00:00 | 0 |
| UPDAT | 2016-09-15 00:00:00 | 2026-10-30 00:00:00 | 0 |

### 9. Values

`LAND1`:

| value | n |
|---|---|
| US | 40 |
| DE | 37 |
| FR | 21 |
| CH | 21 |
| NL | 19 |
| GB | 18 |
| BE | 17 |
| IE | 13 |
| IN | 12 |
| CN | 10 |

`KTOKK`:

| value | n |
|---|---|
| KRED | 208 |

`SPERR`:

| value | n |
|---|---|
|  | 202 |
| X | 6 |

### 10. Links

no outgoing links checked


## fx_rates

File: `sap_fx_rates_tcurr_20261031.xml (6820 bytes)`

### 1. Look (first 3 rows)

| month | currency | rate | rateType |
|---|---|---|---|
| 2025-01 | USD | 1.0789 | M |
| 2025-01 | GBP | 0.8428 | M |
| 2025-01 | CHF | 0.9614 | M |

### 2. Types (as read)

| column_name | column_type |
|---|---|
| month | VARCHAR |
| currency | VARCHAR |
| rate | VARCHAR |
| rateType | VARCHAR |

### 3. Size

109 rows, 4 columns.

### 4. Summary

| column_name | approx_unique | min | max | null_percentage |
|---|---|---|---|---|
| month | 22 | 2025-01 | 2026-10 | 0.00 |
| currency | 5 | CHF | USD | 0.00 |
| rate | 48 | 0.8428 | 90.4500 | 0.00 |
| rateType | 1 | M | M | 0.00 |

### 5. Key

Key `(month, currency)`: 109 distinct of 109 rows.

### 6. Duplicates

Fully identical rows: 0. Keys seen more than once:

none

### 7. Nulls and blanks

none

### 8. Dates

| column | min | max | unparseable |
|---|---|---|---|
| month | 2025-01-01 00:00:00 | 2026-10-01 00:00:00 | 0 |

### 9. Values

`currency`:

| value | n |
|---|---|
| USD | 22 |
| GBP | 22 |
| CHF | 22 |
| CNY | 22 |
| INR | 21 |

`rateType`:

| value | n |
|---|---|
| M | 109 |

### 10. Links

no outgoing links checked


## cost_centers

File: `sap_cost_centers_csks_20261031.csv (2097 bytes)`

### 1. Look (first 3 rows)

| kostl | kokrs | bukrs | cost_center_name | business_unit | responsible | valid_from | valid_to | updated_at |
|---|---|---|---|---|---|---|---|---|
| 0000001100 | SP01 | 1000 | Plant Operations | Pharmaceuticals | Ben Garcia | 2015-01-01 | 9999-12-31 | 2025-01-05T06:00:00Z |
| 0000002100 | SP01 | 2000 | Quality Control | MedTech | Felix Kowalski | 2015-01-01 | 9999-12-31 | 2025-01-05T06:00:00Z |
| 0000003100 | SP01 | 3000 | Packaging Line | Consumer Health | Mila Kowalski | 2015-01-01 | 9999-12-31 | 2025-01-05T06:00:00Z |

### 2. Types (as read)

| column_name | column_type |
|---|---|
| kostl | VARCHAR |
| kokrs | VARCHAR |
| bukrs | VARCHAR |
| cost_center_name | VARCHAR |
| business_unit | VARCHAR |
| responsible | VARCHAR |
| valid_from | VARCHAR |
| valid_to | VARCHAR |
| updated_at | VARCHAR |

### 3. Size

20 rows, 9 columns.

### 4. Summary

| column_name | approx_unique | min | max | null_percentage |
|---|---|---|---|---|
| kostl | 20 | 0000001100 | 0000020100 | 0.00 |
| kokrs | 1 | SP01 | SP01 | 0.00 |
| bukrs | 5 | 1000 | 5000 | 0.00 |
| cost_center_name | 20 | Clinical Operations | Warehouse | 0.00 |
| business_unit | 5 | Consumer Health | R&D | 0.00 |
| responsible | 15 | Ben Garcia | Victor Brown | 0.00 |
| valid_from | 1 | 2015-01-01 | 2015-01-01 | 0.00 |
| valid_to | 2 | 2026-06-30 | 9999-12-31 | 0.00 |
| updated_at | 2 | 2025-01-05T06:00:00Z | 2026-07-01T06:00:00Z | 0.00 |

### 5. Key

Key `(kostl)`: 20 distinct of 20 rows.

### 6. Duplicates

Fully identical rows: 0. Keys seen more than once:

none

### 7. Nulls and blanks

none

### 8. Dates

| column | min | max | unparseable |
|---|---|---|---|
| valid_from | 2015-01-01 00:00:00 | 2015-01-01 00:00:00 | 0 |
| valid_to | 2026-06-30 00:00:00 | 9999-12-31 00:00:00 | 0 |

### 9. Values

`bukrs`:

| value | n |
|---|---|
| 4000 | 4 |
| 5000 | 4 |
| 1000 | 4 |
| 2000 | 4 |
| 3000 | 4 |

`business_unit`:

| value | n |
|---|---|
| Consumer Health | 4 |
| Corporate | 4 |
| Pharmaceuticals | 4 |
| MedTech | 4 |
| R&D | 4 |

### 10. Links

no outgoing links checked


## contracts

File: `ariba_contracts_20261031.json (306309 bytes)`

### 1. Look (first 3 rows)

| contractId | supplierAribaId | supplierVat | categoryId | amount | currency | startDate | endDate | signedDate | autoRenew | status | isDeleted | lineItems |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| CW1000001 | S2000026 | DE173574218 | CAT-221 | 715540.69 | EUR | 2026-10-24 | 2028-10-22 | 2026-10-12 | N | Active | False | 1 |
| CW1000002 | S2000101 | DE939156387 | CAT-211 | 380721.72 | EUR | 2026-07-25 | 2028-07-23 | 2026-07-23 | true | Active | False | 1 |
| CW1000003 | S2000079 | US583736219 | CAT-251 | 172701.04 | EUR | 2026-02-04 | 2029-02-02 | 2026-01-18 | True | Active | False | 1 |

### 2. Types (as read)

| column_name | column_type |
|---|---|
| contractId | VARCHAR |
| supplierAribaId | VARCHAR |
| supplierVat | VARCHAR |
| categoryId | VARCHAR |
| amount | VARCHAR |
| currency | VARCHAR |
| startDate | VARCHAR |
| endDate | VARCHAR |
| signedDate | VARCHAR |
| autoRenew | VARCHAR |
| status | VARCHAR |
| isDeleted | VARCHAR |
| lineItems | VARCHAR |

### 3. Size

268 rows, 13 columns.

### 4. Summary

| column_name | approx_unique | min | max | null_percentage |
|---|---|---|---|---|
| contractId | 275 | CW1000001 | CW1000268 | 0.00 |
| supplierAribaId | 160 | S2000001 | S2999019 | 0.00 |
| supplierVat | 155 | BE179661615 | US991990632 | 0.00 |
| categoryId | 13 | CAT-111 | CAT-251 | 0.00 |
| amount | 262 | 1005000 | 98654.55 | 0.00 |
| currency | 1 | EUR | EUR | 0.00 |
| startDate | 234 | 2023-01-18 | 2028-09-23 | 0.00 |
| endDate | 248 | 2024-01-31 | 2029-11-16 | 0.00 |
| signedDate | 227 | 2023-01-13 | 2026-11-10 | 0.00 |
| autoRenew | 5 | False | true | 0.00 |
| status | 3 | Active | Expired | 0.00 |
| isDeleted | 2 | False | True | 0.00 |
| lineItems | 1 | 1 | 1 | 0.00 |

### 5. Key

Key `(contractId)`: 268 distinct of 268 rows.

### 6. Duplicates

Fully identical rows: 0. Keys seen more than once:

none

### 7. Nulls and blanks

none

### 8. Dates

| column | min | max | unparseable |
|---|---|---|---|
| startDate | 2023-01-18 00:00:00 | 2028-09-23 00:00:00 | 0 |
| endDate | 2024-01-31 00:00:00 | 2029-11-16 00:00:00 | 0 |
| signedDate | 2023-01-13 00:00:00 | 2026-11-10 00:00:00 | 0 |

### 9. Values

`status`:

| value | n |
|---|---|
| Active | 210 |
| Expired | 49 |
| Draft | 9 |

`currency`:

| value | n |
|---|---|
| EUR | 268 |

`autoRenew`:

| value | n |
|---|---|
| True | 65 |
| False | 55 |
| true | 54 |
| N | 49 |
| Y | 45 |

`isDeleted`:

| value | n |
|---|---|
| False | 263 |
| True | 5 |

### 10. Links

- `categoryId` → `categories.category_id`: 0 rows (0 distinct values) with no match.

## categories

File: `category_taxonomy_20261031.csv (2439 bytes)`

### 1. Look (first 3 rows)

| category_id | category_name | parent_category_id | level | unspsc_code | sap_material_group | is_active | valid_from | valid_to | updated_at |
|---|---|---|---|---|---|---|---|---|---|
| CAT-100 | Direct materials |  | 1 |  |  | Y | 2015-01-01 | 9999-12-31 | 2026-01-02T08:00:00Z |
| CAT-200 | Indirect spend |  | 1 |  |  | Y | 2015-01-01 | 9999-12-31 | 2026-01-02T08:00:00Z |
| CAT-110 | Raw materials | CAT-100 | 2 |  |  | Y | 2015-01-01 | 9999-12-31 | 2026-01-02T08:00:00Z |

### 2. Types (as read)

| column_name | column_type |
|---|---|
| category_id | VARCHAR |
| category_name | VARCHAR |
| parent_category_id | VARCHAR |
| level | VARCHAR |
| unspsc_code | VARCHAR |
| sap_material_group | VARCHAR |
| is_active | VARCHAR |
| valid_from | VARCHAR |
| valid_to | VARCHAR |
| updated_at | VARCHAR |

### 3. Size

25 rows, 10 columns.

### 4. Summary

| column_name | approx_unique | min | max | null_percentage |
|---|---|---|---|---|
| category_id | 25 | CAT-100 | CAT-251 | 0.00 |
| category_name | 25 | Active pharmaceutical ingredients | Software licences | 0.00 |
| parent_category_id | 10 | CAT-100 | CAT-250 | 8.00 |
| level | 3 | 1 | 3 | 0.00 |
| unspsc_code | 15 | 12352100 | 85101700 | 40.00 |
| sap_material_group | 15 | CL-CRO | RM-EXC | 40.00 |
| is_active | 2 | N | Y | 0.00 |
| valid_from | 1 | 2015-01-01 | 2015-01-01 | 0.00 |
| valid_to | 2 | 2025-12-31 | 9999-12-31 | 0.00 |
| updated_at | 1 | 2026-01-02T08:00:00Z | 2026-01-02T08:00:00Z | 0.00 |

### 5. Key

Key `(category_id)`: 25 distinct of 25 rows.

### 6. Duplicates

Fully identical rows: 0. Keys seen more than once:

none

### 7. Nulls and blanks

| column | empty | share |
|---|---|---|
| parent_category_id | 2 | 8.0% |
| unspsc_code | 10 | 40.0% |
| sap_material_group | 10 | 40.0% |

### 8. Dates

| column | min | max | unparseable |
|---|---|---|---|
| valid_from | 2015-01-01 00:00:00 | 2015-01-01 00:00:00 | 0 |

### 9. Values

`level`:

| value | n |
|---|---|
| 3 | 15 |
| 2 | 8 |
| 1 | 2 |

`is_active`:

| value | n |
|---|---|
| Y | 23 |
| N | 2 |

### 10. Links

no outgoing links checked
