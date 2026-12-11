{{ config(materialized='incremental', incremental_strategy='merge', unique_key=['product_id'], on_schema_change='fail') }}

select incoming.*
from {{ ref('typed_products') }} incoming
{% if is_incremental() %}
left join {{ this }} existing on incoming.product_id = existing.product_id
where existing.product_id is null or incoming.updated_at > existing.updated_at
{% endif %}
