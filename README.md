# terraform-state-backup-drill

Back up two Terraform states and a CI variable store with [Plakar](https://plakar.io), then
delete them, edit them, roll them back and wipe them, and restore each time. Every restore is
checked byte for byte against the snapshot, against the newest SHA-256 the apply job logged,
and with a `terraform plan` that must show no changes.

Everything runs on one Linux host with no cloud account: a local S3 server (SeaweedFS) holds
one state, a local file holds the other, and the CI variables are dummy values in a JSON
file that stands in for a CI variable store.

```bash
bash scripts/00-tools.sh      # Plakar 1.1.8 + SeaweedFS 4.59 into .tools/bin (pinned SHA-256)
bash scripts/run-all.sh       # the whole experiment from a clean slate, about 1.5 h on a Raspberry Pi 4, ~200 MB of disk
cat results/summary.md
bash scripts/99-clean.sh      # stop S3, delete .work/ and the state files
```

You need Terraform (we used 1.15.8 and did not download a new one), the AWS CLI, `jq`,
`python3` and `script` from util-linux. `run-all.sh` takes `CYCLES`, `ROUNDS` and
`OFFLINE_RUNS` from the environment (defaults 12, 8, 5).

## What each file does

| File | Role |
|---|---|
| `stacks/network/main.tf` | 601 `terraform_data` resources (DNS records and an egress policy). Local backend. Outputs `egress_cidrs` and `api_endpoint`. |
| `stacks/app/main.tf` | 901 `terraform_data` resources and 3 `random_password` resources. S3 backend on `127.0.0.1:8333` with `use_lockfile`. Reads the network outputs through `terraform_remote_state`. |
| `stacks/app/.terraform.lock.hcl` | Pins `hashicorp/random` 3.9.1 with hashes recorded before December 2026. `terraform init -lockfile=readonly` only. |
| `tools/ci_vars.py` | The stand-in CI variable store: 3 projects x 2 environments x 20 variables, dummy values from a fixed seed, one canary value. `seed`, `export`, `import`, `wipe`, `rotate`. |
| `scripts/apply.sh` | The "CI apply job": apply a stack, then append the SHA-256 of `terraform state pull` to `.work/ci-log/applies.log`. |
| `scripts/backup.sh` | Pulls both states and exports the CI variables into tmpfs (`/dev/shm`), copies the stack configs and lock files, and takes one Plakar snapshot. Refuses to snapshot an empty state or an empty variable store. |
| `scripts/detect.sh` | Each state in the newest snapshot (`plakar digest`) must equal the newest apply-log entry for its stack at the snapshot's time: an unlogged hash is an edit, an older logged hash is a rollback, an unreadable digest counts as changed. Walks back to the newest snapshot that passes and prints `plakar diff -recursive` between the two. |
| `scripts/restore.sh` | First checks the snapshot against the apply log as of the snapshot's time (same check as `detect.sh`) and refuses it, writing nothing, if either state fails. Then one `plakar restore` into a private tmpfs directory, and the exact bytes go back: the local state file, the S3 object (`aws s3 cp`), the CI store (`ci_vars.py import`). A state restore is logged like an apply. `--untrusted` restores a failing snapshot anyway and logs it as `untrusted-restore`, which the checks ignore. |
| `scripts/verify.sh` | SHA-256 of each live state equals the snapshot copy and the newest apply-log entry for its stack; `terraform plan -detailed-exitcode` returns 0 for both stacks; the CI export hash equals the snapshot copy; `plakar check` on the snapshot exits 0 and prints no `KO`. Anything unreadable fails. |
| `scripts/break.sh` | `delete`: remove the local state file and its `.backup`, and every version of the S3 object. `tamper`: swap an attacker CIDR into the network output and drop one `random_password` from the app state, serials unchanged, written straight to the file and the bucket. `rollback`: put a genuine older app state (from the first scheduled backup) back into the bucket. `wipe`: delete every CI variable. |
| `scripts/01-up.sh` | Start S3, create the primary and second Plakar stores, apply both stacks, seed the CI store. |
| `scripts/02-schedule.sh` | N cycles of "apply a small change to both stacks, back up". Every 6th cycle rotates one CI variable. `results/schedule.jsonl`. |
| `scripts/03-drill.sh` | Rounds of delete, tamper, rollback, wipe: break, run the scheduled backup and the detector, restore the newest snapshot that passes, verify. For tamper and rollback it also tries to restore the snapshot holding the bad state and records that `restore.sh` refused it. `results/drills.jsonl`, stamped with a hash of the code. |
| `scripts/03b-fresh-store.sh` | Deletes the drill's store (its results are already in `results/`) and builds a fresh one from 10 more apply + backup cycles, so the copy steps fit in about 200 MB of disk. |
| `scripts/04-offline.sh` | `plakar sync` to a second store and `plakar ptar` to one file, then lose both states, the CI store and the primary store, and restore from each copy. `results/offline.jsonl`. |
| `scripts/05-open-cost.sh` | Time `plakar ls` on an encrypted and a plaintext store. |
| `scripts/06-grep-secrets.sh` | Read the S3 state object with the bucket credentials, then search every Plakar store, the ptar and a plaintext Plakar control store for a known password and the canary variable. |
| `scripts/07-state-push-check.sh` | Restore the S3 state with `terraform state push` instead and compare lineage, serial and bytes. |
| `scripts/08-evidence.sh` | Untimed: the plans Terraform prints with the states deleted, one restore session, a second `plakar sync`, and `plakar check` of every snapshot in the ptar. |
| `tools/summarize.py` | `results/summary.md` and `summary.json`. Refuses drill files with mixed code stamps. |

## Notes

- `plakar ptar -k` asks for the source store passphrase on a terminal, so `04-offline.sh`
  runs it under `script(1)` and types the passphrase in.
- Plakar keeps a local cache that grows with the number of snapshots (several hundred MB over
  about 85 snapshots in our first runs). `env.sh` puts it in tmpfs
  (`/dev/shm/tfstate-drill-cache-<uid>`) and the scripts clear it before every timed run
  (`clear_plakar_cache`), so every timed command starts with a cold cache and `.work/` stays
  under about 200 MB.
- The second store is registered with `plakar store add offsite <path> passphrase_cmd=...`
  so `plakar sync` can open it without a prompt.
- Plaintext copies of the states and variables only exist in `/dev/shm` during a backup or
  restore and are deleted afterwards. Scripts run with `umask 077`; temporary files come from
  `mktemp` with an exit trap; the CI store file is written with mode 600.
- The Plakar passphrase is generated into `.work/secrets/plakar.pass` (mode 600). Keep a copy
  of yours somewhere other than the backup store: without it, no snapshot can be read.

## Changes after the first runs

The first full run (commit `029a489`) had checks that could fail open, found in a review of
the scripts. A second run (commit `af75069`) fixed those; a further review found that
`restore.sh` logged any restored state as trusted, so restoring an edited snapshot would have
laundered it into the apply log. A third run was stopped when Plakar's cache crossed our disk
cap. All results in `results/` come from the final full run (code stamp `3ff1b42b049d`) with
every fix:

- `detect.sh` accepted a state if its hash appeared anywhere in the apply log, so a rollback to
  an older, genuine state passed. It now requires the newest entry for that stack at the
  snapshot's time, and a `rollback` scenario tests exactly that.
- `detect.sh` and `verify.sh` treated an unreadable digest or a failed `plakar check` as a pass.
  Both now fail closed.
- `restore.sh` now checks the snapshot against the apply log before it writes anything, and the
  drill records that it refuses the snapshot holding the bad state.
- The second run filled the disk with Plakar's cache during the copy step. The cache now lives
  in tmpfs and is cleared before every timed run, and the copy and total-loss steps run on a
  fresh 10-snapshot store (`03b-fresh-store.sh`).
- `06-grep-secrets.sh` used `grep -q` in a pipeline under `pipefail`, so it reported the S3
  state object as not containing the password when it did. Fixed with a here-string.

## Results

See [`results/summary.md`](results/summary.md). Raw runs are in `results/*.jsonl`; the
tamper diff and the plans Terraform printed after each break are in `results/evidence/`
(password values redacted).

## License

MIT
