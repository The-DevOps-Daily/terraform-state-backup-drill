#!/usr/bin/env python3
"""A stand-in for a CI variable store (think GitLab CI/CD variables).

One JSON file holds every variable of every project. The commands are the
ones a backup job and a restore job need: seed, list, export, import, wipe,
fingerprint. All values are dummy values generated from a seed.
"""
import hashlib
import json
import os
import random
import sys

STORE = os.environ.get("CI_STORE", ".work/ci-store/variables.json")

KEYS = [
    "AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY", "DATABASE_URL", "REDIS_URL",
    "STRIPE_API_KEY", "SENTRY_DSN", "SLACK_WEBHOOK_URL", "DOCKER_HUB_TOKEN",
    "NPM_TOKEN", "TF_API_TOKEN", "SMTP_PASSWORD", "JWT_SIGNING_KEY",
    "GITHUB_APP_PRIVATE_KEY", "CLOUDFLARE_API_TOKEN", "DATADOG_API_KEY",
    "VAULT_ROLE_ID", "COSIGN_PASSWORD", "KUBECONFIG_B64", "S3_BACKUP_KEY",
    "PAGERDUTY_TOKEN",
]
ENVS = ["production", "staging"]


def load():
    if not os.path.exists(STORE):
        return []
    with open(STORE) as f:
        return json.load(f)


def save(rows):
    # The store holds secrets: owner-only directory and file.
    os.makedirs(os.path.dirname(STORE), mode=0o700, exist_ok=True)
    tmp = STORE + ".tmp"
    if os.path.exists(tmp):
        os.unlink(tmp)
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(rows, f, indent=1, sort_keys=True)
    os.replace(tmp, STORE)


def canonical(rows):
    rows = sorted(rows, key=lambda r: (r["project"], r["environment_scope"], r["key"]))
    return json.dumps(rows, indent=1, sort_keys=True) + "\n"


def seed(projects, seed_value, canary):
    rng = random.Random(seed_value)
    rows = []
    for p in range(projects):
        for env in ENVS:
            for key in KEYS:
                rows.append({
                    "project": f"team-{p:02d}/service",
                    "key": key,
                    "value": "dummy-" + "".join(rng.choice("0123456789abcdef") for _ in range(40)),
                    "environment_scope": env,
                    "masked": True,
                    "protected": env == "production",
                })
    # One known value so a test can grep stores and archives for it.
    rows[0]["value"] = canary
    save(rows)
    print(f"seeded {len(rows)} variables in {STORE}")


def fingerprint(rows):
    h = hashlib.sha256(canonical(rows).encode()).hexdigest()
    return {"variables": len(rows), "sha256": h}


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "help"
    if cmd == "seed":
        seed(int(sys.argv[2]), int(sys.argv[3]), sys.argv[4])
    elif cmd == "list":
        for r in sorted(load(), key=lambda r: (r["project"], r["environment_scope"], r["key"])):
            print(f'{r["project"]}\t{r["environment_scope"]}\t{r["key"]}')
    elif cmd == "export":
        sys.stdout.write(canonical(load()))
    elif cmd == "import":
        rows = json.load(sys.stdin)
        save(rows)
        print(f"imported {len(rows)} variables")
    elif cmd == "rotate":
        # Rotate one variable, chosen by a number, to a new dummy value.
        rows = sorted(load(), key=lambda r: (r["project"], r["environment_scope"], r["key"]))
        i = int(sys.argv[2]) % len(rows)
        rows[i]["value"] = "dummy-" + hashlib.sha256(f"rotate-{sys.argv[2]}".encode()).hexdigest()[:40]
        save(rows)
        print(f'rotated {rows[i]["project"]} {rows[i]["environment_scope"]} {rows[i]["key"]}')
    elif cmd == "wipe":
        n = len(load())
        save([])
        print(f"deleted {n} variables")
    elif cmd == "fingerprint":
        print(json.dumps(fingerprint(load())))
    else:
        print("usage: ci_vars.py seed N SEED CANARY | rotate N | list | export | import | wipe | fingerprint")
        sys.exit(2)


if __name__ == "__main__":
    main()
