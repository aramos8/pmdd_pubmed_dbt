{{
    config(
        materialized = 'table',   
        schema = 'staging' 
    )
}}

with raw_ as (
    select *
    from {{ ref('raw_entrez_clean') }} 
),

parsed as (
    select
        pubmed_id,
        nullif(pmc_id, 'N/A') as pmc_id,
        nullif(doi, 'N/A') as doi,
        coalesce(
            try_strptime(pubdate, '%Y-%b-%d'),
            try_strptime(pubdate || '-01', '%Y-%b-%d'),
            try_strptime(pubdate || '-01-01', '%Y-%m-%d'),
            --try_strptime(regexp_extract(pubdate, '^(\d{4})', 1) || '-01-01', '%Y-%m-%d')
        )::date as pubdate,
        try_cast(sub_date as date) as sub_date,
        try_cast(accepted_date as date) as accepted_date,
        nullif(title, 'N/A') as title,
        nullif(abstract, 'N/A') as abstract,

        -- Convert pipe-delimited strings back into native VARCHAR[] lists
        case when pub_type is null or pub_type in ('', 'N/A') then []::varchar[] else string_split(pub_type, ' | ') end as pub_type,
        case when major_mesh is null or major_mesh in ('', 'N/A') then []::varchar[] else list_distinct(string_split(major_mesh, ' | ')) end as major_mesh,
        case when mesh_terms is null or mesh_terms in ('', 'N/A') then []::varchar[] else list_distinct(string_split(mesh_terms, ' | ')) end as mesh_terms,
        case when keywords is null or keywords in ('', 'N/A') then []::varchar[] else list_distinct(string_split(keywords, ' | ')) end as keywords,
        case when chemicals is null or chemicals in ('', 'N/A') then []::varchar[] else list_distinct(string_split(chemicals, ' | ')) end as chemicals,
        case when authors is null or authors in ('', 'N/A') then []::varchar[] else string_split(authors, ' | ') end as authors,
        case when author_ids is null or author_ids in ('', 'N/A') then []::varchar[] else string_split(author_ids, ' | ') end as author_ids,
        case when author_affiliations is null or author_affiliations in ('', 'N/A') then []::varchar[] else string_split(author_affiliations, ' | ') end as author_affiliations,
        case when doi_references is null or doi_references in ('', 'N/A') then []::varchar[] else string_split(doi_references, ' | ') end as doi_references,
        case when pubmed_references is null or pubmed_references in ('', 'N/A') then []::varchar[] else string_split(pubmed_references, ' | ') end as pubmed_references,
        case when pmc_references is null or pmc_references in ('', 'N/A') then []::varchar[] else string_split(pmc_references, ' | ') end as pmc_references
    from raw_
)

select
    pubmed_id,
    pmc_id,
    doi,
    pubdate,
    sub_date,
    accepted_date,
    title,
    abstract,
    pub_type,
    major_mesh,
    mesh_Terms,
    keywords,
    chemicals,
    authors,
    author_ids,
    author_affiliations,
    doi_references,
    pubmed_references,
    pmc_references,
    list_distinct(
        list_concat(
            doi_references,
            list_concat(pubmed_references, pmc_references)
        )
    ) as all_references
from parsed
