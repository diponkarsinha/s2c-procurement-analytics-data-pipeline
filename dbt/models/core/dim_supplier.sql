-- Golden supplier record: one row per VAT number. Attributes come from the most recently
-- changed SAP record; blocked if any of its SAP records is blocked.
with sap as (
    select * from {{ ref('stg_sap__suppliers') }}
    where vat_number is not null
),

ranked as (
    select
        sap.*,
        row_number() over (partition by vat_number order by changed_date desc, supplier_id desc) as rn
    from sap
),

ids as (
    select
        vat_number,
        array_agg(distinct supplier_id) within group (order by supplier_id) as sap_supplier_ids,
        count(distinct supplier_id)  as sap_record_count,
        boolor_agg(is_blocked)       as is_blocked,
        min(created_date)            as first_created_date
    from sap
    group by vat_number
),

ariba as (
    select vat_number, min(ariba_supplier_id) as ariba_supplier_id
    from {{ ref('stg_ariba__contracts') }}
    group by vat_number
)

select
    {{ dbt_utils.generate_surrogate_key(['r.vat_number']) }} as supplier_key,
    r.vat_number,
    r.supplier_name,
    r.country_code,
    r.city,
    r.account_group,
    ids.is_blocked,
    ids.sap_supplier_ids,
    ids.sap_record_count,
    ids.sap_record_count > 1      as has_duplicate_sap_records,
    ariba.ariba_supplier_id,
    ids.first_created_date,
    r.changed_date                as last_changed_date,
    r.bank_country,
    r.iban
from ranked as r
inner join ids on r.vat_number = ids.vat_number
left join ariba on r.vat_number = ariba.vat_number
where r.rn = 1
