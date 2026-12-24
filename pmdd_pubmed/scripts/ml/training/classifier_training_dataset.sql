-- Run this in DuckDB to export a balanced, ready-to-label CSV
COPY (
    WITH bucketed AS (
        SELECT 
            pubmed_id,
            title,
            abstract,
            keywords,
            major_mesh,
            mesh_terms,
            chemicals,
            -- Rough heuristic buckets just to balance sampling pool
            CASE 
                WHEN regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(sertraline|fluoxetine|drospirenone|ssri|clinical trial|placebo|luteal dosing|pharmacotherapy)') THEN 'pharma_hormone_treatments'
                WHEN regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(cognitive behavioral therapy|cbt|mindfulness|psychotherapy|psychosocial|coping)') THEN 'psychological_treatments'
                WHEN regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(calcium|pyridoxine|Vitex agnus-castus|exercise|light therapy|chronotherapy|complementary)') THEN 'naturopathic_treatments'
                WHEN regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(drsp|daily record|diagnosis|screening|comorbidity|premenstrual exacerbation|phenotype)') THEN 'diagnosis__screening'
                WHEN regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(prevalence|epidemiology|quality of life|suicide|stigma|qualitative|burden|lived experience)') THEN 'epidemiology__lived_experience'
                WHEN regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(allopregnanolone|gaba|amygdala|fmri|neuroimaging|progesterone|neurosteroid|hpa axis)') THEN 'neurobiology__hormones'
                WHEN regexp_matches(lower(title || ' ' || coalesce(abstract, '')), '(epigenetics|polymorphism|esr1|gene expression|cytokine|inflammation|rodent|in vitro)') THEN 'cellbio__genetics'
                ELSE 'bucket_other'
            END AS sample_bucket,
            '' AS true_category, -- Blank column to label manually
        FROM staging.stg_pmdd_entrez
        WHERE abstract IS NOT NULL 
          AND length(trim(abstract)) > 100
    ),
    ranked AS (
        SELECT *, row_number() OVER (PARTITION BY sample_bucket ORDER BY random()) AS rn
        FROM bucketed
    )
    SELECT pubmed_id, title, abstract, true_category, notes
    FROM ranked
    WHERE rn <= 30 -- Pulls ~30 per bucket (up to ~210 total)
) TO 'seeds/labeled_publications.csv' (HEADER, DELIMITER ',');