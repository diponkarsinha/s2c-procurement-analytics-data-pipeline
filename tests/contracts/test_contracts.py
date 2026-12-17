"""The contracts accept the source repo's sample delivery and reject broken files."""

import os
import shutil
import sys
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "scripts"))
import validate_contracts as vc

SOURCE = Path(
    os.environ.get(
        "SOURCE_DATA",
        REPO.parent / "s2c-source-contract-data-systems" / "data" / "initial",
    )
)
CONTRACTS = REPO / "contracts"
CC = "sap/cost_centers/sap_cost_centers_csks_20261031.csv"

needs_source = pytest.mark.skipif(
    not SOURCE.exists(), reason="source repo sample data not checked out"
)


@needs_source
def test_sample_delivery_meets_every_contract():
    n, errors = vc.validate(SOURCE, CONTRACTS)
    assert errors == []
    assert n == len(list(CONTRACTS.glob("*.yml")))


def broken_delivery(tmp_path: Path, edit) -> Path:
    """A delivery with only the cost-centre file, changed by `edit(lines)`."""
    src = (SOURCE / CC).read_text().splitlines()
    dest = tmp_path / CC
    dest.parent.mkdir(parents=True)
    dest.write_text("\n".join(edit(src)) + "\n")
    only_cc = tmp_path / "contracts"
    only_cc.mkdir()
    shutil.copy(CONTRACTS / "sap_cost_centers.yml", only_cc)
    return tmp_path


@needs_source
@pytest.mark.parametrize(
    ("edit", "expected"),
    [
        (
            lambda ls: (
                [ls[0].replace("business_unit,", "")]
                + [",".join(r.split(",")[:4] + r.split(",")[5:]) for r in ls[1:]]
            ),
            "missing columns ['business_unit']",
        ),
        (
            lambda ls: [ls[0] + ",extra"] + [r + ",x" for r in ls[1:]],
            "columns not in the contract ['extra']",
        ),
        (lambda ls: ls + [ls[1]], "appear more than once"),
        (
            lambda ls: ls[:1] + [ls[1].replace("2015-01-01", "01.01.2015", 1)] + ls[2:],
            "valid_from has 1 values that are not date",
        ),
        (
            lambda ls: ls[:1] + [ls[1].replace(",1000,", ",9999,", 1)] + ls[2:],
            "bukrs has 1 values outside",
        ),
        (
            lambda ls: ls[:1] + [ls[1].replace("Plant Operations", "", 1)] + ls[2:],
            "cost_center_name empty in 1 rows",
        ),
    ],
    ids=[
        "missing-column",
        "new-column",
        "duplicate-key",
        "bad-date",
        "unknown-code",
        "empty-required",
    ],
)
def test_broken_file_is_rejected(tmp_path, edit, expected):
    root = broken_delivery(tmp_path, edit)
    _, errors = vc.validate(root, root / "contracts")
    assert any(expected in e for e in errors), errors
