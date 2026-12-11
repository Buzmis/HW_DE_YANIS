{{ config(materialized='incremental', incremental_strategy='merge', unique_key=['order_id', 'line_no'], on_schema_change='fail') }}

select incoming.*
from {{ ref('typed_order_items') }} incoming
{% if is_incremental() %}
left join {{ this }} existing on incoming.order_id = existing.order_id and incoming.line_no = existing.line_no
where existing.order_id is null or incoming.updated_at > existing.updated_at
{% endif %}
