-- One row per contract. Each RAW row is a whole file {"contracts": [...]}; FLATTEN makes rows.
-- autoRenew arrives as true/false, "true" or Y/N (rule ARC_AUTORENEW_STYLE): normalised here.
with source as (
    select * from {{ source('raw', 'ariba_contracts_json') }}
),

contracts as (
    select
        c.value                 as contract,
        source._file_name       as source_file,
        source._loaded_at       as loaded_at
    from source,
        lateral flatten(input => source.doc:contracts) as c
),

amendments as (
    select
        contracts.contract:contractId::varchar        as contract_id,
        contracts.loaded_at,
        sum(a.value:valueChange::number(18, 2))       as amendment_value
    from contracts,
        lateral flatten(input => contracts.contract:amendments) as a
    group by 1, 2
)

select
    contract:contractId::varchar                                  as contract_id,
    contract:title::varchar                                       as contract_title,
    contract:supplier.aribaId::varchar                            as ariba_supplier_id,
    contract:supplier.name::varchar                               as supplier_name,
    upper(replace(contract:supplier.vatNumber::varchar, ' ', '')) as vat_number,
    contract:categoryId::varchar                                  as category_id,
    contract:eventId::varchar                                     as sourcing_event_id,
    contract:value.amount::number(18, 2)                          as contract_value,
    contract:value.currency::varchar                              as currency,
    contract:term.startDate::date                                 as start_date,
    contract:term.endDate::date                                   as end_date,
    contract:term.signedDate::date                                as signed_date,
    contract:term.noticePeriodDays::number                        as notice_period_days,
    {{ to_boolean_any('contract:term.autoRenew') }}               as is_auto_renew,
    contract:term.autoRenew::varchar not in ('Y', 'N')            as has_nonstandard_auto_renew,
    contract:status::varchar                                      as contract_status,
    contract:isDeleted::boolean                                   as is_deleted,
    contract:lastStatusChangeAt::timestamp_tz                     as status_changed_at,
    array_size(contract:amendments)                               as amendment_count,
    coalesce(amendments.amendment_value, 0)                       as amendment_value,
    contract:lineItems                                            as line_items,
    contracts.source_file,
    contracts.loaded_at
from contracts
left join amendments
    on contracts.contract:contractId::varchar = amendments.contract_id
   and contracts.loaded_at = amendments.loaded_at
qualify row_number() over (
    partition by contracts.contract:contractId::varchar
    order by contracts.contract:lastStatusChangeAt::timestamp_tz desc, contracts.loaded_at desc
) = 1
