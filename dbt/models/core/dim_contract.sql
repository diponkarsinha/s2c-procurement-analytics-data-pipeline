select
    c.contract_id,
    c.contract_title,
    x.supplier_key,
    c.vat_number,
    c.category_id,
    c.sourcing_event_id,
    c.contract_value,
    c.amendment_value,
    c.contract_value + c.amendment_value              as total_contract_value,
    c.currency,
    c.start_date,
    c.end_date,
    c.signed_date,
    c.notice_period_days,
    c.is_auto_renew,
    c.contract_status,
    c.is_deleted,
    c.end_date < c.start_date                         as has_invalid_term,
    x.supplier_key is not null                        as is_supplier_matched
from {{ ref('int_contracts__checked') }} as c
left join {{ ref('supplier_xref') }} as x
    on x.source_system = 'ARIBA' and c.ariba_supplier_id = x.source_supplier_id
where c.dq_error_rule is null  -- error rules go to QUARANTINE.CONTRACTS_QUARANTINE
