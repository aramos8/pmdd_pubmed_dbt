-- Run this in DuckDB to export a balanced, ready-to-label CSV
copy (
    with bucketed as (
        select 
            pubmed_id,
            title,
            abstract,
            keywords,
            major_mesh,
            mesh_terms,
            chemicals,
            -- Rough heuristic buckets just to balance sampling pool
            case 
                when regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(sertraline|fluoxetine|drospirenone|ssri|clinical trial|placebo|luteal dosing|pharmacotherapy)') then 'pharma_hormone_treatments'
                when regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(cognitive behavioral therapy|cbt|mindfulness|psychotherapy|psychosocial|coping)') then 'psychological_treatments'
                when regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(calcium|pyridoxine|vitex agnus-castus|exercise|light therapy|chronotherapy|complementary)') then 'naturopathic_treatments'
                when regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(drsp|daily record|diagnosis|screening|comorbidity|premenstrual exacerbation|phenotype)') then 'diagnosis__screening'
                when regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(prevalence|epidemiology|quality of life|suicide|stigma|qualitative|burden|lived experience)') then 'epidemiology__lived_experience'
                when regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(allopregnanolone|gaba|amygdala|fmri|neuroimaging|progesterone|neurosteroid|hpa axis)') then 'neurobiology__hormones'
                when regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(epigenetics|polymorphism|esr1|gene expression|cytokine|inflammation|rodent|in vitro)') then 'cellbio__genetics'
                else 'bucket_other'
            end as sample_bucket,
            '' as true_category -- Blank column to label manually
        from staging.stg_pmdd_entrez
        where abstract is not null 
          and length(trim(abstract)) > 100
    ),
    ranked as (
        select *, row_number() over (partition by sample_bucket order by random()) as rn
        from bucketed
    )
    select 
        pubmed_id, 
        title, 
        abstract, 
        keywords, 
        major_mesh, 
        mesh_terms, 
        chemicals, 
        true_category
    from ranked
    where rn <= 30 -- Pulls ~30 per bucket (up to ~210 total)
) to 'pmdd_pubmed/scripts/ml/training/labeled_publications.csv' (header, delimiter ',');
