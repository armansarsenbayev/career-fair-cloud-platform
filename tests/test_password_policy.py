"""CI check: the variant password policy is applied in all three places.

Variant: password_min_length = 14, password_require_symbol = no.
1. Terraform generator (infra/modules/secrets): every generated DB password
   must pass the policy. We read the generator settings from the code and
   generate sample passwords the same way.
2. MySQL validate_password (infra/modules/database user data) gets its values
   from the same Terraform variables.
3. The app checker (/api/admin/check-password) via the Kubernetes ConfigMap.
"""

import re
import secrets
import string
from pathlib import Path

from app.security import check_password

ROOT = Path(__file__).resolve().parents[1]
TFVARS = (ROOT / "infra/terraform.tfvars").read_text()
SECRETS_MAIN = (ROOT / "infra/modules/secrets/main.tf").read_text()
SECRETS_VARS = (ROOT / "infra/modules/secrets/variables.tf").read_text()
DB_USER_DATA = (ROOT / "infra/modules/database/user-data.sh.tftpl").read_text()
CONFIGMAP = (ROOT / "deploy/k8s/10-configmap.yaml").read_text()


def tfvar(name: str) -> str:
    m = re.search(rf'^\s*{name}\s*=\s*"?([^"\n#]+?)"?\s*(#.*)?$', TFVARS, re.M)
    assert m, f"{name} missing in terraform.tfvars"
    return m.group(1).strip()


MIN_LEN = int(tfvar("password_min_length"))
REQUIRE_SYMBOL = tfvar("password_require_symbol") == "true"


def generator_settings() -> dict:
    """The random_password settings from the secrets module."""
    default_len = re.search(r'variable "password_length"\s*{[^}]*default\s*=\s*(\d+)', SECRETS_VARS, re.S)
    block = re.search(r'resource "random_password" "db"\s*{(.*?)\n}', SECRETS_MAIN, re.S).group(1)
    num = {k: int(re.search(rf"{k}\s*=\s*(\d+)", block).group(1)) for k in ("min_upper", "min_lower", "min_numeric")}
    return {"length": max(int(default_len.group(1)), MIN_LEN), **num}


def generate(cfg: dict) -> str:
    """Same rules as Terraform's random_password with special = require_symbol."""
    special = "!#%+=_-"
    pool = string.ascii_letters + string.digits + (special if REQUIRE_SYMBOL else "")
    chars = (
        [secrets.choice(string.ascii_uppercase) for _ in range(cfg["min_upper"])]
        + [secrets.choice(string.ascii_lowercase) for _ in range(cfg["min_lower"])]
        + [secrets.choice(string.digits) for _ in range(cfg["min_numeric"])]
        + ([secrets.choice(special)] if REQUIRE_SYMBOL else [])
    )
    chars += [secrets.choice(pool) for _ in range(cfg["length"] - len(chars))]
    secrets.SystemRandom().shuffle(chars)
    return "".join(chars)


def test_variant_values():
    assert MIN_LEN == 14
    assert REQUIRE_SYMBOL is False


def test_generated_db_passwords_satisfy_policy():
    cfg = generator_settings()
    assert cfg["length"] >= MIN_LEN, "generated passwords are shorter than the policy"
    for _ in range(500):
        pw = generate(cfg)
        result = check_password(pw, MIN_LEN, REQUIRE_SYMBOL)
        assert result["ok"], (pw, result)


def test_weak_passwords_rejected():
    for weak in ("Booth2026", "careerfairbooth2026", "CAREERFAIRBOOTH2026", "CareerFairBooths", "password123"):
        assert check_password(weak, MIN_LEN, REQUIRE_SYMBOL)["ok"] is False, weak


def test_mysql_validate_password_uses_the_variant():
    assert "validate_password.length = $PW_MIN_LEN" in DB_USER_DATA
    assert "validate_password.special_char_count = $PW_SPECIAL" in DB_USER_DATA
    assert "PW_MIN_LEN=${password_min_length}" in DB_USER_DATA


def test_app_checker_config_matches_the_variant():
    assert f'PASSWORD_MIN_LENGTH: "{MIN_LEN}"' in CONFIGMAP
    assert f'PASSWORD_REQUIRE_SYMBOL: "{"yes" if REQUIRE_SYMBOL else "no"}"' in CONFIGMAP
