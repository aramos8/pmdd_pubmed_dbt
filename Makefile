.PHONY: help setup ingest stage train infer build run ui clean

DBT_DIR := pmdd_pubmed
PYTHON := .venv/bin/python
DBT := dbt

help: ## Show available pipeline commands
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

setup: ## Create virtual environment and install dependencies
	pipx install dbt || pipx upgrade dbt
	uv tool install dbt-charts
	python3 -m venv .venv
	$(PYTHON) -m pip install --upgrade pip
	$(PYTHON) -m pip install -r requirements.txt

ingest: ## 1. Download PubMed XML via Entrez and parse to CSV
	bash $(DBT_DIR)/ingestion/pmdd_entrez.sh
	$(PYTHON) $(DBT_DIR)/ingestion/parse_xml_entrez.py

stage: ## 2. Load raw CSV seed and build staging model
	cd $(DBT_DIR) && $(DBT) seed --select raw_entrez_clean
	cd $(DBT_DIR) && $(DBT) build --select stg_pmdd_entrez

train: ## [One-time] Fine-tune SetFit classifier from labeled_publications.csv
	$(PYTHON) $(DBT_DIR)/scripts/ml/training/train_classifier.py

infer: ## 3. Run ML inference and write predictions to DuckDB
	$(PYTHON) $(DBT_DIR)/scripts/ml/inference/infer_publication_categories.py

build: ## 4. Build all intermediate and mart models + run dbt tests
	cd $(DBT_DIR) && $(DBT) build

run: ingest stage infer build ## Run full weekly refresh (ingest -> stage -> infer -> dbt build)

ui: ## Open DuckDB local browser UI
	duckdb -ui $(DBT_DIR)/data/pmdd_pubmed.duckdb
