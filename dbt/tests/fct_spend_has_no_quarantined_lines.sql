-- A PO line that breaks an error rule must not be in the spend fact, even if it was loaded clean
-- earlier and turned bad in a later delivery (fct_spend's post-hook deletes it after the MERGE).
select f.po_line_key
from {{ ref('fct_spend') }} as f
inner join {{ ref('int_po_lines__checked') }} as c
    on f.po_line_key = c.po_line_key
where c.dq_error_rule is not null
