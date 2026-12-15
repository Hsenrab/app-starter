import subprocess
from pathlib import Path

import pytest

pytestmark = pytest.mark.area_checks

CHECK = Path(__file__).resolve().parents[2] / "scripts" / "check-bicep"


def test_bicep_validation_checks_all_files(tmp_path):
    nested = tmp_path / "nested"
    nested.mkdir()
    (tmp_path / "valid.bicep").write_text("param name string = 'test'\n")
    broken = nested / "broken.bicep"
    broken.write_text("this is not valid bicep\n")
    result = subprocess.run(
        [CHECK, tmp_path], capture_output=True, text=True, check=False
    )
    assert result.returncode != 0
    assert "broken.bicep" in result.stderr

    broken.unlink()
    result = subprocess.run(
        [CHECK, tmp_path], capture_output=True, text=True, check=False
    )
    assert result.returncode == 0, result.stderr
