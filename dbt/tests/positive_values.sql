select 'products' as entity, product_id::text as business_key from {{ ref('products') }} where price <= 0
union all
select 'order_items', order_id::text || '/' || line_no::text from {{ ref('order_items') }} where quantity <= 0 or unit_price <= 0
