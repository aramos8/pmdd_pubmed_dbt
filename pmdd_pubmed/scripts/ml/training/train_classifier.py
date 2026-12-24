import ast
from pathlib import Path
import numpy as np
import pandas as pd
import torch
from datasets import Dataset
from setfit import SetFitModel, Trainer, TrainingArguments
from sklearn.metrics import classification_report
from sklearn.model_selection import train_test_split


VALID_CATEGORIES = [
    "pharma_hormone_treatments",
    "psychological_treatments",
    "naturopathic_treatments",
    "diagnosis__screening",
    "epidemiology__lived_experience",
    "neurobiology__hormones",
    "cellbio__genetics",
    "out_of_scope",
]

# Resolves to <repo_root>/pmdd_pubmed/ml_artifacts/pubmed_work_classifier
MODEL_ARTIFACT_DIR = Path(__file__).resolve().parents[3] / "ml_artifacts" / "pubmed_work_classifier"
SEEDS_CSV_PATH = Path(__file__).resolve().parents[3] / "seeds" / "labeled_publications.csv"


def format_publication_text(row: pd.Series) -> str:
    def clean(val) -> str:
        # 1. Unpack CSV-serialized arrays like "['term1', 'term2']"
        if isinstance(val, str) and val.startswith("[") and val.endswith("]"):
            try:
                val = ast.literal_eval(val)
            except (ValueError, SyntaxError):
                pass

        # 2. Handle native lists/arrays (from DuckDB/dbt) or parsed CSV lists
        if isinstance(val, (list, tuple, np.ndarray)):
            items = [str(x).strip() for x in val if pd.notna(x) and str(x).strip() != ""]
            return ", ".join(items) if items else "None"

        # 3. Handle plain strings or nulls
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
    df = pd.read_csv(SEEDS_CSV_PATH)
    df = df[df["true_category"].notna() & (df["true_category"].str.strip() != "")].copy()
    df["true_category"] = df["true_category"].str.strip()

    invalid = set(df["true_category"]) - set(VALID_CATEGORIES)
    if invalid:
        raise ValueError(f"Found invalid category labels in CSV: {invalid}")

    print("Label counts per category:")
    print(df["true_category"].value_counts(), "\n")

    df["text"] = df.apply(format_publication_text, axis=1)

    label2id = {label: idx for idx, label in enumerate(VALID_CATEGORIES)}
    df["label"] = df["true_category"].map(label2id)

    # Keep true_category in eval_df during the split
    train_df, eval_df = train_test_split(
        df[["text", "label", "true_category"]],
        test_size=0.2,
        random_state=42,
        stratify=df["label"],
    )


    train_dataset = Dataset.from_pandas(train_df.reset_index(drop=True))
    eval_dataset = Dataset.from_pandas(eval_df.reset_index(drop=True))

    device = "mps" if torch.backends.mps.is_available() else "cpu"
    print(f"Training SetFit on device: {device}")

    model = SetFitModel.from_pretrained(
        "pritamdeka/S-PubMedBert-MS-MARCO",
        labels=VALID_CATEGORIES,
    )
    model.model_body.max_seq_length = 256
    model = model.to(device)


    args = TrainingArguments(
        batch_size=4,
        num_epochs=1,
        num_iterations=8,
        eval_strategy="epoch",
        save_strategy="epoch",
        load_best_model_at_end=True,
    )

    trainer = Trainer(
        model=model,
        args=args,
        train_dataset=train_dataset,
        eval_dataset=eval_dataset,
    )

    trainer.train()

    preds = model.predict(eval_df["text"].tolist())
    # Ensure preds are strings (handles both string labels or integer IDs across SetFit versions)
    pred_labels = [VALID_CATEGORIES[p] if isinstance(p, (int, np.integer)) else str(p) for p in preds]

    print("\n--- Validation QA Report ---")
    print(classification_report(
        eval_df["true_category"].tolist(),
        pred_labels,
        labels=VALID_CATEGORIES,
        zero_division=0,
    ))


    MODEL_ARTIFACT_DIR.mkdir(parents=True, exist_ok=True)
    model.save_pretrained(str(MODEL_ARTIFACT_DIR))
    print(f"Model saved to {MODEL_ARTIFACT_DIR}")


if __name__ == "__main__":
    main()
