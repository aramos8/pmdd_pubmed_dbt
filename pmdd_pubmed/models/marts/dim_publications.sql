{{
    config(
        materialized = 'table',   
        schema = 'main' 
    )
}}

with staged as (
    select *
    from {{ ref('stg_pmdd_entrez') }}
),


authors_pack as (
    select
        pubmed_id,
        author_details
    from {{ ref('int_author_details') }}
),

keyterms_pack as (
    select
        pubmed_id,
        array_agg(
            {
                'keyterm': keyterm,
                'keyterm_category': keyterm_category
            }
            order by keyterm_category, keyterm
        ) as keyterms
    from {{ ref('int_keyterms') }}
    group by pubmed_id
)

select
    s.pubmed_id,
    s.pmc_id,
    s.doi,
    s.pubdate,
    s.sub_date,
    s.accepted_date,
    s.title,
    s.abstract,
    s.pub_type,
    s.major_mesh,
    coalesce(k.keyterms, []) as keyterms,
    coalesce(a.author_details, []) as author_details,
    s.all_references
from staged s
left join authors_pack as a
    using (pubmed_id)
left join keyterms_pack as k
    using (pubmed_id)


    