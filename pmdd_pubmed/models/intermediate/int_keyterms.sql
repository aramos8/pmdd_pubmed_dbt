-- This query pulls all keywords, MeSH terms, and chemicals from stg_pmdd_entrez
-- and creates a consolidated, categorized list of keyterms.
{{
    config(
        materialized = 'table',
        schema = 'intermediate'
    )
}}

-- 1. Unnest all three term lists into scalar varchar rows first (prevents dbt0209 array type errors)
with unnested_terms as (
    select
        pubmed_id,
        'keyword' as term_source,
        unnest(keywords) as raw_keyterm
    from {{ ref('stg_pmdd_entrez') }}

    union all

    select
        pubmed_id,
        'mesh' as term_source,
        unnest(mesh_terms) as raw_keyterm
    from {{ ref('stg_pmdd_entrez') }}

    union all

    select
        pubmed_id,
        'chemical' as term_source,
        unnest(chemicals) as raw_keyterm
    from {{ ref('stg_pmdd_entrez') }}
),

-- 2. Generate singular forms and assign categories in one place
categorized as (
    select
        pubmed_id,
        raw_keyterm as keyterm,
        regexp_replace(raw_keyterm, 's$', '') as singular_keyterm,
        case
            when term_source = 'chemical' then 'Drug Therapy'
            when lower(raw_keyterm) like '%drug therapy%' then 'Drug Therapy'
            when lower(raw_keyterm) like '%pharmacotherapy%' then 'Drug Therapy'
            when lower(raw_keyterm) like '%hormone%therapy' then 'Drug Therapy'
            when lower(raw_keyterm) like '%estrogen%therapy' then 'Drug Therapy'
            when lower(raw_keyterm) like '%chemotherapy%' then 'Drug Therapy'
            when lower(raw_keyterm) like '%phytotherapy%' then 'Drug Therapy'
            when lower(raw_keyterm) like '%radiotherapy%' then 'Drug Therapy'
            when lower(raw_keyterm) like '%exercise%' then 'Non-Drug Therapy'
            when lower(raw_keyterm) like '%therapy%' then 'Non-Drug Therapy'
            when lower(raw_keyterm) like '%stimulation%' then 'Non-Drug Therapy'
            when lower(raw_keyterm) like '%symptom%' then 'Symptoms'
            when lower(raw_keyterm) like '%food crav%' then 'Symptoms'
            when lower(raw_keyterm) like '%depression%' then 'Symptoms'
            when lower(raw_keyterm) like '%dizz%' then 'Symptoms'
            when lower(raw_keyterm) like '%headache%' then 'Symptoms'
            when lower(raw_keyterm) like '%irritab%' then 'Symptoms'
            when lower(raw_keyterm) like '%anxiety%' then 'Symptoms'
            when lower(raw_keyterm) like '%sleep%' then 'Symptoms'
            when lower(raw_keyterm) like '%pain%' then 'Symptoms'
            when lower(raw_keyterm) like '%fatigue%' then 'Symptoms'
            when lower(raw_keyterm) like '%impuls%' then 'Symptoms'
            when lower(raw_keyterm) like '%dysmenorrhea%' then 'Symptoms'
            when lower(raw_keyterm) like '%negativ%' then 'Symptoms'
            when lower(raw_keyterm) like '%memory%' then 'Symptoms'
            when lower(raw_keyterm) like 'suicid%' then 'Symptoms'
        end as keyterm_category
    from unnested_terms
    where raw_keyterm is not null
      and raw_keyterm != 'N/A'
),

-- 3. Collapse plural forms when the singular form exists in the corpus
clean_1 as (
    select
        pubmed_id,
        keyterm,
        case
            when lower(singular_keyterm) in (select distinct lower(keyterm) from categorized)
                then singular_keyterm
            else keyterm
        end as keyterm_clean
    from categorized
),

-- 4. Standardize synonyms and abbreviations
clean_2 as (
    select
        pubmed_id,
        keyterm,
        case
            when keyterm_clean in ('PMDD/PMS', 'PMS/PMDD', 'PMS/premenstrual dysphoric disorder') 
                or lower(keyterm_clean) like '%premenstrual dysphoric disorder%'
                or lower(keyterm_clean) like '%premenstrual dysphoric syndrome%'
            then 'PMDD'
            when keyterm_clean in ('GABAA-receptor', 'GABAA receptor', 'GABA(A) receptor', 'GABAAR', 'GABA-AR') then 'GABAA receptor'
            when lower(keyterm_clean) like '%premenstrual syndrome%' then 'PMS'
            when lower(keyterm_clean) in ('combined oral contraceptive pills (cocps)', 'combined oral contraceptive pill') then 'Combined Oral Contraceptive Pills (COCPS)'
            when lower(keyterm_clean) like 'cognitive%behavio%ral therapy'
              or lower(keyterm_clean) = 'thérapie cognitive et comportementale' then 'Cognitive Behavioral Therapy'
            when lower(keyterm_clean) like '%ssri%' then 'SSRI'
            when lower(keyterm_clean) like '%serotonin%uptake inhibitor%' then 'SSRI'
            when lower(keyterm_clean) like 'serotonin%nor%ine re%uptake inhibitor%' then 'SNRI'
            else keyterm_clean
        end as keyterm_clean,
        array_agg(keyterm) over (partition by lower(keyterm_clean)) as terms
    from clean_1
),

-- 5. Pick a canonical casing per term group and re-attach categories
clean_3 as (
    select distinct
        clean_2.pubmed_id,
        min(clean_2.keyterm_clean) over (partition by clean_2.terms) as keyterm,
        categorized.keyterm_category
    from clean_2
    left join categorized
        on clean_2.pubmed_id = categorized.pubmed_id
        and (clean_2.keyterm = categorized.keyterm or clean_2.keyterm = categorized.singular_keyterm)
        and categorized.keyterm_category is not null
)

select distinct
    * exclude (keyterm_category),
    coalesce(max(keyterm_category) over (partition by keyterm), 'Other') as keyterm_category
from clean_3
