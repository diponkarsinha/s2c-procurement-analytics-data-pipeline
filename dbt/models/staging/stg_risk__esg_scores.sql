-- One row per supplier (by VAT) from the latest weekly risk file; older assessments are replaced.
with source as (
    select * from {{ source('raw', 'risk_esg_json') }}
),

suppliers as (
    select
        s.value                                 as item,
        source.doc:generatedAt::timestamp_tz    as generated_at,
        source.doc:schemaVersion::varchar       as schema_version,
        source._file_name                       as source_file,
        source._loaded_at                       as loaded_at
    from source,
        lateral flatten(input => source.doc:suppliers) as s
)

select
    upper(replace(item:supplier.vatNumber::varchar, ' ', ''))  as vat_number,
    item:supplier.name::varchar                                 as supplier_name,
    item:supplier.dunsNumber::varchar                           as duns_number,
    item:supplier.country::varchar                              as country_code,
    item:scores.financialRisk::number                           as financial_risk,
    item:scores.paydex::number                                  as paydex,
    item:scores.failureScore::number                            as failure_score,
    item:esg.ecovadisScore::number                              as ecovadis_score,
    item:esg.medal::varchar                                     as esg_medal,
    try_to_date(item:assessedAt::varchar)                       as assessed_date,
    try_to_date(item:nextReviewDue::varchar)                    as next_review_due,
    generated_at,
    schema_version,
    source_file,
    loaded_at
from suppliers
where item:supplier.vatNumber is not null
qualify row_number() over (
    partition by upper(replace(item:supplier.vatNumber::varchar, ' ', ''))
    order by generated_at desc, try_to_date(item:assessedAt::varchar) desc, loaded_at desc
) = 1
