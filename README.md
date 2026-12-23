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
| `scripts/backup.sh` | Takes a lock (one backup at a time), pulls both states and exports the CI variables into tmpfs (`/dev/shm`), copies the stack configs and lock files, and takes one Plakar snapshot. Refuses to snapshot an empty state or an empty variable store. |
| `scripts/detect.sh` | Each state in the newest snapshot (`plakar digest`) must equal the newest trusted apply-log entry for its stack at the snapshot's time. A mismatch (a hash never logged, an older logged hash, or an unreadable digest) exits 3. Walks back to the newest snapshot that matches and prints `plakar diff -recursive` between the two, with secret values redacted. |
| `scripts/restore.sh` | Restores only a snapshot it can trust: by default each state in it must equal the newest trusted apply-log entry for its stack right now (the current baseline), and nothing is added to the log. `--rollback` restores an older baseline on purpose (the snapshot must have matched the log at its own time; logged as `rollback-restore`). `--untrusted` restores anyway and logs `untrusted-restore`, which the checks ignore. Refusals exit 4 and write nothing. Then one `plakar restore` into a private tmpfs directory, and the exact bytes go back: the local state file, the S3 object (`aws s3 cp`), the CI store (`ci_vars.py import`). |
| `scripts/verify.sh` | The raw bytes in place (local state file, S3 object) and `terraform state pull` of each stack have the snapshot copy's SHA-256, and the pull equals the newest trusted apply-log entry; `terraform plan -detailed-exitcode` returns 0 for both stacks; the CI export hash equals the snapshot copy; `plakar check` exits 0, prints `OK` and no `KO`. Anything unreadable fails. Exits 1 if any check fails. |
| `scripts/scheduled.sh` | The job to schedule: `backup.sh`, then `detect.sh`. Exits 3 (alert) when the backup is refused or the newest snapshot does not match the apply log. |
| `scripts/break.sh` | `delete`: remove the local state file and its `.backup`, and every version of the S3 object. `tamper`: swap an attacker CIDR into the network output and drop one `random_password` from the app state, serials unchanged, written straight to the file and the bucket. `rollback`: put a genuine older app state (from the first scheduled backup) back into the bucket. `wipe`: delete every CI variable. |
| `scripts/01-up.sh` | Start S3, create the primary and second Plakar stores, apply both stacks, seed the CI store. |
| `scripts/02-schedule.sh` | N cycles of "apply a small change to both stacks, back up". Every 6th cycle rotates one CI variable. `results/schedule.jsonl`. |
| `scripts/03-drill.sh` | Rounds of delete, tamper, rollback, wipe: break, run `scheduled.sh` (timed as "detect"), restore the newest snapshot that passes, verify. For tamper and rollback it also tries to restore the snapshot holding the bad state and records that `restore.sh` refused it. `results/drills.jsonl`, stamped with a hash of the code. |
| `scripts/03b-fresh-store.sh` | Deletes the drill's store (its results are already in `results/`) and builds a fresh one from 10 more apply + backup cycles, so the copy steps fit in about 200 MB of disk. |
| `scripts/04-offline.sh` | `plakar sync` to a second store and `plakar ptar` to one file, then lose both states, the CI store and the primary store, and restore from each copy. `results/offline.jsonl`. |
| `scripts/05-open-cost.sh` | Time `plakar ls` on an encrypted and a plaintext store. |
| `scripts/06-grep-secrets.sh` | Read the S3 state object with the bucket credentials, then search every Plakar store, the ptar and a plaintext Plakar control store for a known password and the canary variable. |
| `scripts/07-state-push-check.sh` | Restore the S3 state with `terraform state push` instead and compare lineage, serial and bytes. |
| `scripts/08-evidence.sh` | Untimed: the plans Terraform prints with the states deleted, one restore session, a second `plakar sync`, and `plakar check` of every snapshot in the ptar, state sizes and the store's key-derivation settings. |
| `tools/summarize.py` | `results/summary.md` and `summary.json`. Refuses drill files with mixed code stamps. |

## Notes

- `plakar ptar -k` asks for the source store passphrase on a terminal, so `04-offline.sh`
  runs it under `script(1)` and types the passphrase in.
- Plakar keeps a local cache that grows with the number of snapshots (several hundred MB over
  about 85 snapshots in our first runs). `env.sh` puts it in tmpfs
  (`/dev/shm/tfstate-drill-cache-<uid>`) and the scripts clear it before every timed run
  (`clear_plakar_cache`) before every scenario run, so each run starts with a cold cache and
  `.work/` stays under about 200 MB. Commands inside one run can reuse what earlier commands of
  that run cached.
- The second store is registered with `plakar store add offsite <path> passphrase_cmd=...`
  so `plakar sync` can open it without a prompt.
- Plaintext copies of the states and variables only exist in `/dev/shm` during a backup or
  restore and are deleted afterwards. Scripts run with `umask 077`; temporary files come from
  `mktemp` with an exit trap; the CI store file is written with mode 600.
- The Plakar passphrase is generated into `.work/secrets/plakar.pass` (mode 600). Keep a copy
  of yours somewhere other than the backup store: without it, no snapshot can be read.

## Changes after the first runs

Earlier full runs are in the history (commits `029a489`, `af75069`, `7ab10ee`); the results in `results/` are from code stamp `a08b3ef84f1f`. Reviews of the
scripts found checks that could fail open, and each fix was followed by a new full run. All
results in `results/` come from the last full run, with every fix below:

- `detect.sh` accepted a state if its hash appeared anywhere in the apply log, so a rollback to
  an older, genuine state passed. It now requires the newest entry for that stack, and a
  `rollback` scenario tests exactly that.
- `detect.sh` and `verify.sh` treated an unreadable digest or a failed `plakar check` as a pass,
  and `verify.sh` exited 0 even when a check failed. Both fail closed now, and the summary
  exits 1 if any run failed, was not detected as expected, or restored the wrong snapshot.
- `restore.sh` logged whatever it restored as trusted, so restoring an edited snapshot would have
  laundered it into the apply log, and an older genuine snapshot could be restored silently. It
  now restores only the current baseline unless told otherwise, and does not write the log
  for a normal restore, so `verify.sh` checks against the apply job's own record.
- `verify.sh` compared `terraform state pull` output only; it now also hashes the raw local
  file and the S3 object.
- The detector's diff, which includes secret values, went to a log on disk unredacted. It is
  redacted before it is printed now.
- The drill runs `scheduled.sh` (backup, then detect) as the scheduled job, instead of calling
  the two separately.
- The second run filled the disk with Plakar's cache during the copy step. The cache now lives
  in tmpfs and is cleared before every scenario run, and the copy and total-loss steps run on
  a fresh 10-snapshot store (`03b-fresh-store.sh`).
- `06-grep-secrets.sh` used `grep -q` in a pipeline under `pipefail`, so it reported the S3
  state object as not containing the password when it did. It also counted a read error as
  zero matches. Both fixed; it now also checks that the plaintext control store holds the
  snapshot.

### Fixes after the final run

A second review of the final code found five more ways a check could pass when it should not.
These were fixed after the run, so the current scripts no longer hash to the results' code stamp.
A smoke test (not a measured run) exercised each fix. None of them changes a recorded result:

- `06-grep-secrets.sh` could print a count of 0 after a failed `grep`, because the failure
  happened inside `printf`'s arguments. Counts are now taken in plain assignments first. It
  also checks that the plaintext control holds the exact snapshot it searches.
- `restore.sh` applied `--rollback` and `--untrusted` only when the snapshot was off the
  baseline, and accepted them for variable restores. Modes are now handled on their own, and
  only for state restores. A missing or unreadable snapshot now exits 5, a guard refusal 4.
- `03-drill.sh` counted any exit 4 as a guard refusal; it now also requires the baseline message.
  In the recorded runs the refused snapshot had just been read by the detector.
- `summarize.py` now also fails on missing drill results and on uneven or mixed offline runs.
- The redaction in `env.sh` covers the two secret fields this demo has (`result` and
  `bcrypt_hash`); other resources need their own patterns.

## Results

See [`results/summary.md`](results/summary.md). Raw runs are in `results/*.jsonl`; the
tamper diff and the plans Terraform printed after each break are in `results/evidence/`
(password values redacted).

## License

MIT
