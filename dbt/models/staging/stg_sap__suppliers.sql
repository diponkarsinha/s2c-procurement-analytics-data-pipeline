-- CREMAS IDoc: one row per IDOC, latest change per SAP supplier number.
-- XMLGET reads child elements; bank fields are PII (masked for REPORTER in Phase 3).
with source as (
    select * from {{ source('raw', 'sap_suppliers_xml') }}
),

parsed as (
    select
        xmlget(doc, 'E1LFA1M')                                 as lfa1,
        xmlget(xmlget(doc, 'E1LFA1M'), 'E1LFBKM')              as bank,
        xmlget(xmlget(doc, 'EDI_DC40'), 'DOCNUM'):"$"::varchar as idoc_number,
        _file_name,
        _loaded_at
    from source
),

typed as (
    select
        xmlget(lfa1, 'LIFNR'):"$"::varchar                          as supplier_id,
        xmlget(lfa1, 'NAME1'):"$"::varchar                          as supplier_name,
        xmlget(lfa1, 'LAND1'):"$"::varchar                          as country_code,
        xmlget(lfa1, 'ORT01'):"$"::varchar                          as city,
        upper(replace(xmlget(lfa1, 'STCEG'):"$"::varchar, ' ', '')) as vat_number,
        xmlget(lfa1, 'KTOKK'):"$"::varchar                          as account_group,
        coalesce(xmlget(lfa1, 'SPERR'):"$"::varchar = 'X', false)   as is_blocked,
        try_to_date(xmlget(lfa1, 'ERDAT'):"$"::varchar, 'YYYYMMDD') as created_date,
        try_to_date(xmlget(lfa1, 'UPDAT'):"$"::varchar, 'YYYYMMDD') as changed_date,
        xmlget(bank, 'BANKS'):"$"::varchar                          as bank_country,
        xmlget(bank, 'BANKL'):"$"::varchar                          as bank_key,
        xmlget(bank, 'IBAN'):"$"::varchar                           as iban,
        idoc_number,
        _file_name                                                  as source_file,
        _loaded_at                                                  as loaded_at
    from parsed
)

select * from typed
qualify row_number() over (
    partition by supplier_id
    order by changed_date desc, idoc_number desc, loaded_at desc
) = 1
