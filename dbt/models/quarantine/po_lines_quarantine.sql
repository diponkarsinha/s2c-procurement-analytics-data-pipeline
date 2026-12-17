-- PO lines that break an error rule: kept here with the rule and a readable reason, out of the marts.
select
    po_line_key,
    dq_error_rule                                   as rule_id,
    case dq_error_rule
        when 'POI_SUPPLIER_EXISTS' then 'Supplier ' || supplier_id || ' not in SAP supplier master'
        when 'POI_QTY_POSITIVE' then 'Quantity is ' || coalesce(quantity::varchar, 'empty')
        when 'POI_FX_AVAILABLE' then 'No FX rate for ' || currency || ' up to ' || to_char(order_month, 'YYYY-MM')
    end                                             as reason,
    source_file,
    loaded_at,
    current_timestamp()                             as quarantined_at
from {{ ref('int_po_lines__checked') }}
where dq_error_rule is not null
