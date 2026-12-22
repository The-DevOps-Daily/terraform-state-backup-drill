# Results

```text
date_utc=2026-12-22T17:54:09Z
terraform=1.15.8
plakar=Welcome to plakar !
seaweedfs=4.59 60e76eee9075655a9020b59f1251431b2241f40a
host=Raspberry Pi 4 Model B Rev 1.1, 4 cores, 3 GB RAM
```

## Scheduled backups

24 cycles of "apply a small change to both stacks, then back up". Seconds, median (min-max).

| Step | Seconds |
|---|---|
| Apply both stacks | 19.4 (18.2-25.1) |
| Backup (2 state pulls + CI export + one snapshot) | 7.4 (7.2-9.0) |

Backed-up set: 2,049,644 bytes. Store after cycle 1: 6,730,972 bytes; after cycle 24: 57,650,255 bytes.

## Drills

Code stamp `5f357bfa3718`. Seconds, median (min-max).

| Scenario | Runs | All checks passed | Restored the expected snapshot | Detect | Restore | Verify |
|---|---|---|---|---|---|---|
| delete | 10 | 10 | 10 | 6.1 (5.9-8.1) | 7.3 (7.1-8.8) | 24.8 (23.2-35.2) |
| tamper | 10 | 10 | 10 | 28.9 (27.4-33.5) | 7.4 (7.3-8.1) | 24.1 (23.3-34.3) |
| wipe | 10 | 10 | 10 | 6.9 (6.8-7.6) | 5.1 (5.0-6.0) | 10.7 (10.2-12.0) |

Tamper runs where the detector flagged both changed states: 10 of 10.

## Offsite copy and ptar

sync to the second store: 94.4 s; ptar export: 53.9 s; 65 snapshots. Primary store 141,899,511 bytes, second store 143,503,859 bytes, ptar 4,188,641 bytes.

Total loss (both states, the CI store and the primary store), restored from each copy:

| Copy | Runs | All checks passed | Restore | Verify |
|---|---|---|---|---|
| offsite | 5 | 5 | 18.4 (17.6-20.2) | 24.4 (23.8-27.6) |
| ptar | 5 | 5 | 18.2 (17.5-20.2) | 24.4 (23.9-27.8) |

## Opening a store

`plakar ls` on a one-snapshot store: encrypted 5.5 (5.0-5.5) s, plaintext 0.2 (0.2-0.3) s (5 runs each).

## secrets-grep.json

```json
{
  "s3_state_object_via_api": {
    "password_readable": false
  },
  "ci_store": {
    "files_with_password": 0,
    "files_with_canary": 1
  },
  "plakar_primary": {
    "files_with_password": 0,
    "files_with_canary": 0
  },
  "plakar_offsite": {
    "files_with_password": 0,
    "files_with_canary": 0
  },
  "ptar": {
    "files_with_password": 0,
    "files_with_canary": 0
  },
  "plaintext_plakar_control": {
    "files_with_password": 1,
    "files_with_canary": 1
  },
  "snapshot": "b96b93fd"
}
```

## state-push-check.json

```json
{
  "snapshot": "b96b93fd",
  "terraform_version": "1.15.8",
  "snapshot_lineage": "cc0c019d-b1bc-5c53-22df-907bbbe50c87",
  "pushed_lineage": "3940f627-102d-9002-2657-1be94bc25c1e",
  "snapshot_serial": 25,
  "pushed_serial": 1,
  "resources_and_outputs_identical": true,
  "sha256_identical": false
}
```
