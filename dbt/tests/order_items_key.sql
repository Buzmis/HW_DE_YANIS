select order_id, line_no from {{ ref('order_items') }}
group by order_id, line_no having count(*) > 1
