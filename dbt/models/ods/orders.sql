{{ config(materialized='incremental', incremental_strategy='merge', unique_key=['order_id'], on_schema_change='fail') }}

select incoming.*
from {{ ref('typed_orders') }} incoming
{% if is_incremental() %}
left join {{ this }} existing on incoming.order_id = existing.order_id
where existing.order_id is null or incoming.updated_at > existing.updated_at
{% endif %}
