import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
import security_checks as s


def test_masked_values_are_recognised():
    assert s.all_masked(["****1234", None, "****9"])
    assert not s.all_masked(["****1234", "DE89370400440532013000"])
    assert not s.all_masked([None])  # nothing to judge proves nothing


def test_real_values_are_not_masked():
    assert s.none_masked(["DE89370400440532013000"])
    assert not s.none_masked(["****1234"])


def test_regions_must_add_up_and_each_see_something():
    assert s.regions_add_up(100.0, {"EMEA": 60.0, "AMER": 30.0, "APAC": 10.0})
    assert not s.regions_add_up(100.0, {"EMEA": 60.0, "AMER": 30.0, "APAC": 0.0})
    assert not s.regions_add_up(100.0, {"EMEA": 60.0, "AMER": 30.0, "APAC": 5.0})
