import xml.etree.ElementTree as ET
from pathlib import Path
from typing import List, Optional, Union
import pandas as pd

# Anchor paths to pmdd_pubmed/ regardless of where the terminal runs python
PROJECT_ROOT = Path(__file__).resolve().parents[1]
XML_PATH = PROJECT_ROOT / "data" / "pmdd_entrez.xml"
CSV_OUT_PATH = PROJECT_ROOT / "seeds" / "raw_entrez_clean.csv"

LIST_DELIMITER = " | "  # Used to flatten multi-value fields for CSV


def squish(text: Optional[str]) -> str:
    """Trims and collapses internal whitespace/tabs, returning 'N/A' if blank."""
    if not text:
        return "N/A"
    cleaned = " ".join(text.split())
    return cleaned if cleaned else "N/A"


def node_text(node: Optional[ET.Element], do_squish: bool = True) -> str:
    """Extracts all text inside an XML element, including inline tags like <i> or <sub>."""
    if node is None:
        return "N/A"
    raw = "".join(node.itertext())
    return squish(raw) if do_squish else (raw.strip() or "N/A")


def get_scalar(pub_elem: ET.Element, xpath: str, do_squish: bool = True) -> str:
    """Extracts a single child text value or returns 'N/A'."""
    return node_text(pub_elem.find(xpath), do_squish=do_squish)


def get_list(
    pub_elem: ET.Element,
    xpath: str,
    do_squish: bool = True,
    keep_na: bool = False,
) -> Union[List[str], str]:
    """
    Extracts all matching child text values as a list, or 'N/A' if none exist.
    Set keep_na=True for author-aligned fields (author_affiliations, author_ids)
    so 1-to-1 positional indexing with `authors` is preserved.
    """
    nodes = pub_elem.findall(xpath)
    values = []
    for node in nodes:
        val = node_text(node, do_squish=do_squish)
        if keep_na:
            values.append(val)
        elif val and val != "N/A":
            values.append(val)
    return values if values else "N/A"


def get_abstract(pub_elem: ET.Element, include_labels: bool = True) -> str:
    """Extracts full abstract text (including <AbstractText> sections) into a single string."""
    abstract_nodes = pub_elem.findall("./abstract")
    if not abstract_nodes:
        return "N/A"

    sections = []
    for abs_node in abstract_nodes:
        sub_nodes = abs_node.findall("./AbstractText")
        if sub_nodes:
            for sub in sub_nodes:
                text = node_text(sub, do_squish=True)
                if text != "N/A":
                    label = sub.attrib.get("Label") or sub.attrib.get("NlmCategory")
                    sections.append(f"{label}: {text}" if (include_labels and label) else text)
        else:
            text = node_text(abs_node, do_squish=True)
            if text != "N/A":
                sections.append(text)

    return " ".join(sections) if sections else "N/A"


def parse_date_str(raw_date: str) -> str:
    """Parses YYYY-MM-DD dates; returns '' if invalid or 'N/A'."""
    if raw_date == "N/A":
        return ""
    parsed = pd.to_datetime(raw_date, errors="coerce")
    return parsed.strftime("%Y-%m-%d") if pd.notna(parsed) else ""


def parse_publications(xml_path: Path) -> pd.DataFrame:
    tree = ET.parse(xml_path)
    root = tree.getroot()

    records = []
    for pub in root.findall(".//Publication"):
        row = {
            "pubmed_id": get_scalar(pub, "./pubmed_id"),
            "pmc_id": get_scalar(pub, "./pmc_id"),
            "doi": get_scalar(pub, "./doi"),
            "pub_type": get_list(pub, "./pub_type/type"),
            "sub_date": parse_date_str(get_scalar(pub, "./sub_date")),
            "accepted_date": parse_date_str(get_scalar(pub, "./accepted_date")),
            "pubdate": get_scalar(pub, "./pubdate"),
            "major_mesh": get_list(pub, "./major_mesh/major_mesh_term"),
            "mesh_terms": get_list(pub, "./mesh_terms/mesh_term"),
            "keywords": get_list(pub, "./keywords/keyword"),
            "chemicals": get_list(pub, "./chemicals/chemical"),
            "title": get_scalar(pub, "./title", do_squish=False),
            "abstract": get_abstract(pub, include_labels=True),
            "authors": get_list(pub, "./authors/author"),
            "author_ids": get_list(pub, "./author_ids/author_id", keep_na=True),
            "author_affiliations": get_list(pub, "./author_affiliations/affiliation", keep_na=True),
            "doi_references": get_list(pub, "./doi_references/doi_reference"),
            "pubmed_references": get_list(pub, "./pubmed_references/pubmed_reference"),
            "pmc_references": get_list(pub, "./pmc_references/pmc_reference"),
        }
        records.append(row)

    return pd.DataFrame(records)


def main():
    df = parse_publications(XML_PATH)

    df_csv = df.copy()
    for col in df_csv.columns:
        df_csv[col] = df_csv[col].apply(
            lambda x: LIST_DELIMITER.join(x) if isinstance(x, list) else x
        )

    CSV_OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    df_csv.to_csv(CSV_OUT_PATH, index=False)
    print(f"Wrote {len(df_csv)} rows to {CSV_OUT_PATH}")


if __name__ == "__main__":
    main()
