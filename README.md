# PMDD Publications in PubMed

An end-to-end, reproducible ELT and NLP pipeline for tracking and categorizing Premenstrual Dysphoric Disorder (PMDD) scientific literature from PubMed.

This project automates:
1. **Ingestion:** Downloading PMDD publication metadata from PubMed via NCBI Entrez and parsing XML into structured CSVs.
2. **Staging & Transformation:** Modeling publication metadata, cleaned key terms, and consolidated author affiliations in **dbt (v2)** and **DuckDB**.
3. **ML Classification:** Categorizing each publication by research focus using a fine-tuned **SetFit + PubMedBERT** classifier.
4. **Reporting:** Building downstream analytics and visualizations (updated weekly via GitHub Actions; dashboard link TBD).

---

## Architecture

```text
PubMed (Entrez XML)
   │
   ▼
parse_xml_entrez.py ──► raw_entrez_clean (dbt seed)
                              │
                              ▼
                       stg_pmdd_entrez
                        ├──► int_keyterms ───────────────┐
                        ├──► int_authors ────────────────┼──► dim_publications
                        └──► [SetFit ML Inference] ──────┤
                                   │                     │
                                   ▼                     │
                          infer_publication_categories ──┘
```

## Project Structure

```text
|-- logs
  |  |-- dbt.log
  |  |-- query_log.sql
  |-- Makefile
  |-- pmdd_pubmed
  |  |-- data
  |  |  |-- pmdd_entrez.xml
  |  |  |-- pmdd_pubmed.duckdb
  |  |  |-- pmdd_pubmed.duckdb.wal
  |  |-- dbt_project.yml
  |  |-- ingestion
  |  |  |-- parse_xml_entrez.py
  |  |  |-- pmdd_entrez.sh
  |  |-- macros
  |  |  |-- generate_schema_name.sql
  |  |-- ml_artifacts
  |  |-- models
  |  |  |-- intermediate
  |  |  |  |-- int_author_details.sql
  |  |  |  |-- int_author_details.yml
  |  |  |  |-- int_keyterms.sql
  |  |  |  |-- int_keyterms.yml
  |  |  |-- marts
  |  |  |  |-- dim_publications.sql
  |  |  |  |-- dim_publications.yml
  |  |  |-- sources.yml
  |  |  |-- staging
  |  |  |  |-- stg_pmdd_entrez.sql
  |  |  |  |-- stg_pmdd_entrez.yml
  |  |-- package-lock.yml
  |  |-- packages.yml
  |  |-- scripts
  |  |  |-- int_work_categories.py
  |  |  |-- ml
  |  |  |  |-- inference
  |  |  |  |-- training
  |  |  |  |  |-- labeled_publications.csv
  |  |-- seeds
  |  |  |-- raw_entrez_clean.csv
  |  |  |-- seeds_schema.yml
  |-- README.md
  |-- requirements.txt
  ```

---

## Quickstart & Usage

Built with open-source tools (**Python**, **DuckDB**, **dbt v2**, and **SetFit**) so any researcher or academic lab can adapt this pipeline to their own research area.

### 1. Environment Setup

Create and activate an isolated Python virtual environment, then install the required dependencies:

```bash
# Option A: Automated via Makefile
make setup
source .venv/bin/activate

# Option B: Manual setup
python3 -m venv .venv
source .venv/bin/activate
pip install --upgrade pip
pip install -r requirements.txt
```

### 2. Run the Full Pipeline (Weekly Refresh)
```bash
make run
```
This runs the four recurring pipeline stages in sequence:
1. `make ingest` — Downloads PubMed XML via `pmdd_entrez.sh` and parses it via `parse_xml_entrez.py`.
2. `make stage` — Loads the raw CSV seed and builds `stg_pmdd_entrez`.
3. `make infer` — Scores all staged publications using the saved SetFit model and writes `raw.raw_work_categories` to DuckDB.
4. `make build` — Runs all intermediate models, `dim_publications`, and `schema.yml` data quality tests.

### 3. Train / Retrain the ML Model (One-Time or After Adding Labels)
Model weights (`ml_artifacts/`) are excluded from Git. To generate or retrain the local classifier from `pmdd_pubmed/scripts/ml/training/labeled_publications.csv`:
```bash
make train
```

To compress the model to host in Github Releases:
```
tar -czf setfit-model.tar.gz -C pmdd_pubmed/ml_artifacts/pubmed_work_classifier .
```

### 4. Explore Locally in DuckDB UI
```bash
make ui
```

---

## Publication Classification Model

To categorize publications by research focus, this pipeline uses a fine-tuned **[SetFit](https://huggingface.co/docs/setfit/index)** classifier built on top of **[`pritamdeka/S-PubMedBert-MS-MARCO`](https://huggingface.co/pritamdeka/S-PubMedBert-MS-MARCO)**.

* **Base Model (`S-PubMedBert-MS-MARCO`):** A domain-specific biomedical sentence transformer initialized from Microsoft's **PubMedBERT** (pre-trained from scratch on PubMed abstracts and full-text articles) and fine-tuned on the **MS MARCO** passage-ranking dataset to generate high-quality semantic embeddings for scientific text.
* **Fine-Tuning Approach (SetFit):** Using a curated, manually labeled seed dataset (`pmdd_pubmed/scripts/ml/training/labeled_publications.csv`), the model is fine-tuned via contrastive learning on concatenated publication metadata (`Title`, `Major MeSH`, `Keywords`, `MeSH Terms`, `Chemicals`, and `Abstract`) paired with a multi-class logistic regression classification head.
* **Output Taxonomy:** Classifies each publication into one of seven canonical PMDD research sub-categories (rolled up into three parent themes: *Treatments*, *Diagnosis & Symptoms*, and *Disease Biology*) plus an `out_of_scope` filter, alongside a prediction confidence score.

### Current Model Fit & Roadmap

As it stands, the baseline classifier performs well on high-support categories (`epidemiology__lived_experience`, `pharma_hormone_treatments`, `neurobiology__hormones`), while future iterations will expand training examples for low-support classes (`psychological_treatments`, `naturopathic_treatments`, `cellbio__genetics`, and `out_of_scope`) to improve macro F1.

```text
--- Validation QA Report ---
                                precision    recall  f1-score   support

     pharma_hormone_treatments       0.80      0.80      0.80         5
      psychological_treatments       0.00      0.00      0.00         1
       naturopathic_treatments       0.50      1.00      0.67         2
          diagnosis__screening       0.50      0.80      0.62         5
epidemiology__lived_experience       1.00      0.80      0.89        10
        neurobiology__hormones       0.83      0.71      0.77         7
             cellbio__genetics       0.67      1.00      0.80         2
                  out_of_scope       1.00      0.33      0.50         3

                      accuracy                           0.74        35
                     macro avg       0.66      0.68      0.63        35
                  weighted avg       0.79      0.74      0.74        35
```

## Upcoming work

- [] Re-train classifier model to improve fit
- [] Update report (instead of dynamic dashboard write it report style to fit static nature) 

