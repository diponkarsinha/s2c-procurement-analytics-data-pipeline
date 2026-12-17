-- One row per month and currency. 1 EUR = rate x currency (rate type M).
-- Each RAW row is one <Cube time="YYYY-MM"> with child <Cube currency rate rateType/> elements.
with source as (
    select * from {{ source('raw', 'sap_fx_rates_xml') }}
),

rates as (
    select
        to_date(source.doc:"@time"::varchar || '-01')  as rate_month,
        child.value:"@currency"::varchar                as currency,
        try_to_decimal(child.value:"@rate"::varchar, 18, 6) as rate,
        child.value:"@rateType"::varchar                as rate_type,
        source._file_name                               as source_file,
        source._loaded_at                               as loaded_at
    from source,
        lateral flatten(input => source.doc:"$") as child
    where child.value:"@currency" is not null
)

select * from rates
qualify row_number() over (partition by rate_month, currency order by loaded_at desc, source_file desc) = 1
