import ast
from pathlib import Path
import duckdb
import numpy as np
import pandas as pd
import torch
from setfit import SetFitModel

# Adjust DB_PATH if your .duckdb file lives somewhere else
PROJECT_ROOT = Path(__file__).resolve().parents[3]
DB_PATH = PROJECT_ROOT / "./data/pmdd_pubmed.duckdb"
MODEL_ARTIFACT_DIR = PROJECT_ROOT / "ml_artifacts" / "pubmed_work_classifier"


CATEGORY_METADATA = {
    "pharma_hormone_treatments": {
        "sub_category": "Pharmacological & Hormonal Treatments",
        "parent_category": "Treatments",
    },
    "psychological_treatments": {
        "sub_category": "Psychological & Behavioral Therapies",
        "parent_category": "Treatments",
    },
    "naturopathic_treatments": {
        "sub_category": "Lifestyle, Nutritional & Complementary",
        "parent_category": "Treatments",
    },
    "diagnosis__screening": {
        "sub_category": "Diagnosis, Screening & Subtypes",
        "parent_category": "Diagnosis & Symptoms",
    },
    "epidemiology__lived_experience": {
        "sub_category": "Epidemiology, Quality of Life & Lived Experience",
        "parent_category": "Diagnosis & Symptoms",
    },
    "neurobiology__hormones": {
        "sub_category": "Neurobiology & Hormones",
        "parent_category": "Disease biology",
    },
    "cellbio__genetics": {
        "sub_category": "Cell Biology and Genetics",
        "parent_category": "Disease biology",
    },
    "out_of_scope": {
        "sub_category": "Not Relevant / Out of Scope",
        "parent_category": "Out of Scope",
    },
}

def format_publication_text(row: pd.Series) -> str:
    def clean(val) -> str:
        if isinstance(val, str) and val.startswith("[") and val.endswith("]"):
            try:
                val = ast.literal_eval(val)
            except (ValueError, SyntaxError):
                pass
        if isinstance(val, (list, tuple, np.ndarray)):
            items = [str(x).strip() for x in val if pd.notna(x) and str(x).strip() != ""]
            return ", ".join(items) if items else "None"
        if pd.isna(val) or str(val).strip() in ("", "[]"):
            return "None"
        return str(val).strip()

    mesh_val = row.get("mesh_Terms") if "mesh_Terms" in row else row.get("mesh_terms")

    return (
        f"Title: {clean(row.get('title'))} | "
        f"Major MeSH: {clean(row.get('major_mesh'))} | "
        f"Keywords: {clean(row.get('keywords'))} | "
        f"MeSH: {clean(mesh_val)} | "
        f"Chemicals: {clean(row.get('chemicals'))} | "
        f"Abstract: {clean(row.get('abstract'))}"
    )

def main():
    con = duckdb.connect(str(DB_PATH))

    stg_df = con.execute("""
        SELECT
            pubmed_id,
            title,
            major_mesh,
            keywords,
            mesh_Terms,
            chemicals,
            abstract
        FROM staging.stg_pmdd_entrez
    """).df()

    texts = stg_df.apply(format_publication_text, axis=1).tolist()

    device = "mps" if torch.backends.mps.is_available() else "cpu"
    print(f"Running inference on {len(texts)} publications using device: {device}")

    classifier = SetFitModel.from_pretrained(str(MODEL_ARTIFACT_DIR)).to(device)
    classifier.model_body.max_seq_length = 256

    probs = classifier.predict_proba(texts, batch_size=16)
    labels = classifier.labels

    pred_indices = probs.argmax(axis=1)
    pred_categories = [labels[idx] for idx in pred_indices]
    pred_confidences = [round(float(probs[i][idx]), 4) for i, idx in enumerate(pred_indices)]

    result_df = pd.DataFrame({
        "pubmed_id": stg_df["pubmed_id"],
        "work_canonical_sub_category": pred_categories,
        "work_sub_category": [CATEGORY_METADATA[c]["sub_category"] for c in pred_categories],
        "work_parent_category": [CATEGORY_METADATA[c]["parent_category"] for c in pred_categories],
        "prediction_confidence": pred_confidences,
    })

    con.execute("CREATE SCHEMA IF NOT EXISTS ml_inferences")
    con.execute("CREATE OR REPLACE TABLE ml_inferences.infer_publication_categories AS SELECT * FROM result_df")
    print(f"Wrote {len(result_df)} rows to ml_inferences.infer_publication_categories")
    con.close()

if __name__ == "__main__":
    main()
