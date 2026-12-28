{{
    config(
        materialized = 'table',   
        schema = 'intermediate' 
    )
}}

with staged as (
    select *
    from {{ ref('stg_pmdd_entrez') }}
),

-- 1. Generate 1-based positional index for each author in the publication
author_indices as (
    select
        pubmed_id,
        authors,
        author_ids,
        author_affiliations,
        unnest(generate_series(1, array_length(authors))) as idx
    from staged
    where array_length(authors) > 0
),

-- 2. Pair each author with their 1-to-1 author_id and raw_affiliation_name
author_rows as (
    select
        pubmed_id,
        idx as author_index,
        authors[idx] as author_name,
        nullif(author_ids[idx], 'N/A') as author_id,
        nullif(author_affiliations[idx], 'N/A') as raw_affiliation_name
    from author_indices
),

-- 3. Split multi-institution strings (';' or '|||') per author
author_affiliation_segments as (
    select
        pubmed_id,
        author_index,
        unnest(regexp_split_to_array(raw_affiliation_name, '\s*(?:;|\|\|\|)\s*')) as aff_segment
    from author_rows
    where raw_affiliation_name is not null
),

-- 4. Extract clean university/hospital names and aggregate back per author
author_clean_affiliations as (
    select
        pubmed_id,
        author_index,
        list_distinct(
            list_filter(
                array_agg(
                    nullif(
                        rtrim(
                            trim(
                                coalesce(
                                    nullif(
                                        regexp_extract(
                                            aff_segment,
                                            '(?i)(?:^|,\s*|from the\s+|and the\s+|and \s+)([^,]*\b(?:Universit\p{L}*|Universidade?|Institutet|Hospit(?:al|ai)s?|Hôpital|Clinics?|Clinique|Medical Cent(?:er|re)s?|Health Sciences? Cent(?:er|re)s?|Centro de|Institutes?|Instituto|Institut|Academy of Sciences|School of Medicine|College of Medicine|Faculty of Medicine|UNSW|NIH|NIMH|NHS)(?:(?:\s|\.|-|$)[^,]*)?)',
                                            1
                                        ),
                                        ''
                                    ),
                                    regexp_extract(
                                        aff_segment,
                                        '(?i)(?:^|,\s*|from the\s+|and the\s+)([^,]*\b(?:Colleges?|Schools?|Services|Associations?|Cent(?:er|re)s?|Centro|Pharma|Foundations?|Cornell)\b[^,]*)',
                                        1
                                    )
                                )
                            ),
                            '.'
                        ),
                        ''
                    )
                ),
                x -> x is not null
            )
        ) as clean_affiliation_name
    from author_affiliation_segments
    where trim(aff_segment) != ''
    group by pubmed_id, author_index
),

-- 5. Pack ordered author_details STRUCT[] per publication
authors_packed as (
    select
        a.pubmed_id,
        array_agg(
            {
                'author_index': a.author_index,
                'author_name': a.author_name,
                'author_id': a.author_id,
                'raw_affiliation_name': a.raw_affiliation_name,
                'clean_affiliation_name': coalesce(c.clean_affiliation_name, []::varchar[])
            }
            order by a.author_index
        ) as author_details
    from author_rows a
    left join author_clean_affiliations c
        using (pubmed_id, author_index)
    group by a.pubmed_id
)

select 
    pubmed_id,
    author_details
from authors_packed