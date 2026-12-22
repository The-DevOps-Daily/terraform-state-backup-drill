# Results

```text
date_utc=2026-12-22T21:48:42Z
terraform=1.15.8
plakar=plakar/v1.1.8
seaweedfs=4.59 60e76eee9075655a9020b59f1251431b2241f40a
host=Raspberry Pi 4 Model B Rev 1.1, 4 cores, 3.7 GB RAM
```

## Scheduled backups

12 cycles of "apply a small change to both stacks, then back up". Seconds, median (min-max).

| Step | Seconds |
|---|---|
| Apply both stacks | 20.5 (18.5-23.1) |
| Backup (2 state pulls + CI export + one snapshot) | 9.0 (7.9-10.4) |

Backed-up set: 2,049,644 bytes. Store after cycle 1: 6,344,045 bytes; after cycle 12: 30,347,582 bytes.

## Drills

Code stamp `3ff1b42b049d`. Seconds, median (min-max).

| Scenario | Runs | All checks passed | Restored the expected snapshot | Detect | Restore | Verify |
|---|---|---|---|---|---|---|
| delete | 8 | 8 | 8 | 10.6 (10.2-12.0) | 17.0 (15.5-18.0) | 23.5 (20.0-25.8) |
| tamper | 8 | 8 | 8 | 27.5 (25.4-34.4) | 16.3 (15.7-19.5) | 20.2 (19.5-28.7) |
| rollback | 8 | 8 | 8 | 26.7 (25.0-28.5) | 16.6 (15.7-17.3) | 22.2 (19.3-25.4) |
| wipe | 8 | 8 | 8 | 11.7 (10.9-12.5) | 14.5 (13.4-15.4) | 9.6 (9.1-11.8) |

Tamper runs where the detector flagged both changed states: 8 of 8.
Tamper and rollback runs where restore.sh refused the snapshot holding the bad state: 16 of 16.
Rollback runs where the detector flagged exactly the app state: 8 of 8.

## Offsite copy and ptar

sync to the second store: 12.8 s; ptar export: 12.7 s; 10 snapshots. Primary store 24,422,143 bytes, second store 23,718,038 bytes, ptar 1,292,339 bytes.

Total loss (both states, the CI store and the primary store), restored from each copy:

| Copy | Runs | All checks passed | Restore | Verify |
|---|---|---|---|---|
| offsite | 5 | 5 | 41.7 (40.2-44.4) | 21.3 (20.0-28.6) |
| ptar | 5 | 5 | 41.6 (40.3-44.6) | 20.1 (19.3-21.6) |

## Opening a store

`plakar ls` on a one-snapshot store: encrypted 4.6 (4.4-5.3) s, plaintext 0.1 (0.1-0.1) s (5 runs each).

## secrets-grep.json

```json
{
  "s3_state_object_via_api": {
    "password_readable": true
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
  "snapshot": "cc73fed8"
}
```

## state-push-check.json

```json
{
  "snapshot": "cc73fed8",
  "terraform_version": "1.15.8",
  "snapshot_lineage": "6a741ffc-b3f3-5e91-15f4-849509b10745",
  "pushed_lineage": "6fa43d21-d8fb-7b20-b95f-7bece6fc59f9",
  "snapshot_serial": 23,
  "pushed_serial": 1,
  "resources_and_outputs_identical": true,
  "sha256_identical": false
}
```
