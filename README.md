# PMDD Publications in Pubmed

This repository includes a simple ETL pipeline for PMDD literature in PubMed. 

The project includes all scripts and modelling required to process PMDD (premenstrual disphoric disorder) publication metadata from PubMed. 
1. Downloading PMDD publication metadata from PubMed using ENTREZ, 
1. Staging the downloaded data into a dedicated dbt project
1. Transforming the PMDD data into a clean table showing publication details, including: 
    - Publication date
    - Abstract
    - Keyterms
    - Author details
1. Building a report using dbt charts

The pipeline is updated weekly using GitHub Actions. The final report can be found in TBD. 

## Using this pipeline

The pipeline is built using open source tools, mainly dbt (v2) and DuckDB. The objective is to make this accessible to anyone interested in learning more about the scientific developments in PMDD, as well as any academic lab who whiches to establish a PubMed local pipeline for their specific area of research. 



To navigate database locally in browser:
```
duckdb -ui ./data/pmdd_pubmed.duckdb
```