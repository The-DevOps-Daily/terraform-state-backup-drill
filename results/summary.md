# Results

```text
date_utc=2026-12-22T23:27:15Z
terraform=1.15.8
plakar=plakar/v1.1.8
seaweedfs=4.59 60e76eee9075655a9020b59f1251431b2241f40a
host=Raspberry Pi 4 Model B Rev 1.1, 4 cores, 3.7 GB RAM
```

## Scheduled backups

12 cycles of "apply a small change to both stacks, then back up". Seconds, median (min-max).

| Step | Seconds |
|---|---|
| Apply both stacks | 15.6 (14.2-21.6) |
| Backup (2 state pulls + CI export + one snapshot) | 7.7 (7.3-9.6) |

Backed-up set: 2,049,644 bytes. Store after cycle 1: 6,016,679 bytes; after cycle 12: 32,022,768 bytes.

## Drills

Code stamp `a08b3ef84f1f`. Seconds, median (min-max).

| Scenario | Runs | All checks passed | Restored the expected snapshot | Detect | Restore | Verify |
|---|---|---|---|---|---|---|
| delete | 8 | 8 | 8 | 10.5 (10.2-11.9) | 15.8 (15.2-16.2) | 22.2 (21.2-24.8) |
| tamper | 8 | 8 | 8 | 25.3 (24.5-36.0) | 15.6 (15.3-17.5) | 22.4 (21.1-24.3) |
| rollback | 8 | 8 | 8 | 25.8 (25.3-26.7) | 15.6 (15.2-17.4) | 24.2 (21.0-30.5) |
| wipe | 8 | 8 | 8 | 11.3 (10.9-11.9) | 14.0 (13.9-14.4) | 9.3 (9.1-13.0) |

Tamper runs where the detector flagged both changed states: 8 of 8.
Tamper and rollback runs where restore.sh refused the snapshot holding the bad state: 16 of 16.
Rollback runs where the detector flagged exactly the app state: 8 of 8.

## Offsite copy and ptar

sync to the second store: 15.6 s; ptar export: 12.6 s; 10 snapshots. Primary store 25,945,145 bytes, second store 24,173,944 bytes, ptar 1,290,936 bytes.

Live data and primary store lost (both states, the CI store, the primary Plakar store), restored from each copy:

| Copy | Runs | All checks passed | Restore | Verify |
|---|---|---|---|---|
| offsite | 5 | 5 | 41.7 (39.4-44.2) | 22.4 (21.0-25.7) |
| ptar | 5 | 5 | 39.5 (39.2-44.5) | 23.8 (21.0-31.4) |

## Opening a store

`plakar ls` on a one-snapshot store: encrypted 4.4 (4.3-4.4) s, plaintext 0.1 (0.1-0.1) s (5 runs each).

## secrets-grep.json

```json
{
  "s3_state_object_via_api": {
    "password_readable": true,
    "canary_readable": false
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
  "snapshot": "10abefe6"
}
```

## state-push-check.json

```json
{
  "snapshot": "10abefe6",
  "terraform_version": "1.15.8",
  "snapshot_lineage": "3a788283-a63a-0524-199a-8c131494e03c",
  "pushed_lineage": "aa126f9b-fe15-7a1c-5ab0-805d608f7a8f",
  "snapshot_serial": 23,
  "pushed_serial": 1,
  "resources_and_outputs_identical": true,
  "sha256_identical": false
}
```
