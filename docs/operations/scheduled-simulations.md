# Scheduled simulations on the host

This runbook sets up and operates the simulations that run on Staging with no person present ([#336](https://github.com/TailTag-Game/tailtag/issues/336)). [ADR 0015](../adrs/0015-run-staging-simulations-unattended-with-standing-credentials.md) gives the decision and the accepted risks. The [operations guide](simulation-operations.md) gives the cadence, and how to read a result. The [host runbook](simulation-host.md) gives the host, the releases, and the recovery rules.

A merge of this page starts nothing. The schedule starts only after the owner completes the [setup](#set-up-the-schedule), the [host proof](#prove-the-host), and the last step of that proof.

## What runs

A systemd timer starts the night at 08:15 UTC each day. It does not start a missed night later.

| Night (UTC) | Runs, in order |
| --- | --- |
| Monday | smoke, normal, post-event |
| Tuesday | smoke, normal, hotspot |
| Wednesday | smoke, normal, retry |
| Thursday | smoke, normal, soak |
| Saturday | smoke, normal, weekend |
| Friday and Sunday | smoke, normal |

Before each run, the service does these checks. If one check fails, it starts nothing more that night, and a refused run leaves no run directory.

- The schedule is armed. The `arm` command writes a file that expires after 30 days.
- The time is from 08:00 to before 10:00 UTC.
- No recovery hold exists. A recovery hold is a file that blocks new runs until a person looks.
- No other run uses the host, and no run container remains.
- Both credentials are readable and have the correct form.

The first failed run ends the night. Nothing removes its recovery hold automatically.

The smoke unit does the same checks, but not the first two. It works while the schedule is disarmed, for example after a promotion.

## Layout

| Path | Owner | Contents |
| --- | --- | --- |
| `/srv/tailtag-simulator` | root | `releases`, `operator` (the workspaces), `tools`, and `current`, a link to the release in use |
| `/srv/tailtag-simulator/incoming` | `tailtag_sim` | Uploads for the next release |
| `/srv/tailtag-simulator/runs` and `operator-state` | `tailtag_run` | A copy of the evidence that `tailtag_sim` can only read |
| `/var/lib/tailtag-simulator` | `tailtag_run`, private | The real run state, holds, locks, and the arm file |
| `/etc/credstore.encrypted/tailtag-sim.*` | root | Three encrypted credentials |
| `/srv/tailtag-simulator.attended` | root | The attended layout from before the setup |

`task sim-host-collect` works as before, with the same `HOST_ROOT`. The service updates the copy after each run stops.

## Daily commands

Run these commands as `tailtag_sim` over SSH. The login can start these four units, and it can stop `nightly` and `smoke`. It has no other system right.

Arm the schedule for 30 days:

```sh
systemctl start tailtag-sim-control@arm.service
```

Disarm the schedule:

```sh
systemctl start tailtag-sim-control@disarm.service
```

Run a smoke test now. The command waits for the end of the run. Exit code 0 is a pass.

```sh
systemctl start tailtag-sim@smoke.service
```

Stop a night. The run closes its Staging session first, and that can take 25 minutes.

```sh
systemctl stop tailtag-sim@nightly.service
```

If systemd answers that the stop is destructive, a caller started the run with a special job mode. As root, run `systemctl list-jobs`, cancel the job of that unit with `systemctl cancel JOB`, and stop the unit again. Then find out who started it.

Read the state:

```sh
cd /srv/tailtag-simulator/operator-state
cat armed.json last-nightly.json last-smoke.json
systemctl is-active tailtag-sim@nightly.service tailtag-sim@smoke.service
```

No `armed.json` means that the schedule is disarmed. Disarming does not stop a run that is active. It stops the next one.

| Result | Meaning |
| --- | --- |
| `passed` | All runs passed |
| `failed_PROFILE` | That run failed. Follow [After a failed night](#after-a-failed-night) |
| `interrupted` | The run is active, or it died |
| `not_armed`, `arm_expired` | Arm the schedule |
| `outside_window` | A run started before 08:00 UTC, or the night took too long |
| `held` | A recovery hold exists |
| `host_busy`, `leftover_container`, `host_unknown` | Another runner, a run container, or a Docker failure |
| `credentials_rejected` | A credential has the wrong form |

If a start fails and the result file did not change, another night or smoke run is active, or a credential file is missing.

## Pause the schedule

1. Disarm the schedule.
2. In Healthchecks.io, pause the check `staging-simulation`. If you do not, a disarmed night reports a failure, because a forgotten pause must be visible.
3. After the pause, arm the schedule and resume the check.
4. After the next night, make sure that the check shows a success. A resumed check does not report a missed night before its first signal.

## Change Staging

Use this order for a promotion, a reset, a reseed, a Blueprint sync, a restart, and a variable change:

1. Disarm the schedule.
2. Make sure that `nightly` and `smoke` are both inactive. If one is active, wait, or stop it.
3. Make the change. If a Blueprint sync [deploys Staging](../development/staging.md#deploys-outside-the-promotion), do a controlled promotion too.
4. If the change starts a new API instance, wait 5 minutes. The old instance can still answer after a deploy is live. A smoke test that reaches it stops with `identity_mismatch` and can leave a recovery hold.
5. Run a smoke test. It must pass.
6. Arm the schedule.

Do not change Staging from 08:00 to 10:30 UTC, unless you disarmed the schedule first.

## After a failed night

Healthchecks.io emails the owner for a failed, missed, or too long night. The email for a missed or too long night comes 135 minutes after the start time. A crash of the run or of the host sends no failure, so its email also comes then. The check then stays down until a night passes. A second bad night sends no new alert, only the daily reminder.

1. Read `last-nightly.json`. If no recovery hold exists, correct the reason and stop here.
2. Collect or copy the evidence of the run.
3. Follow the [recovery rules](simulation-host.md#recovery-and-refusal-handling) from your own computer. They tell you when a receipt is trusted. Do not write a receipt before the cleanup of that exact run is verified.
4. In the provider console, as root, write that receipt to `/root/receipt.json`. Do not upload it, because the SSH login can change an upload. Set `RUN_ID` to the run ID, and resolve the hold:

   ```sh
   cd /srv/tailtag-simulator/current
   runuser -u tailtag_run -- .venv/bin/python -m tailtag_simulator.host_schedule recover "$RUN_ID" < /root/receipt.json &&
     rm /root/receipt.json
   ```

   The command removes a leftover container of a run, resolves the hold, and updates the copy. It refuses while a run is active.
5. If it prints `refused-drops`, the container left a file that the host did not accept. Read `/var/lib/tailtag-simulator/refused-drops/RUN_ID` as untrusted data. Then remove that directory as root.
6. Run a smoke test. It must pass before the next night.

## Set up the schedule

The owner does these steps. Never paste a private key, the Clerk key, or the ping URL into a chat, an issue, or a shell argument.

### 1. Create the Render account of the simulator

1. Create a Render account that only the simulator uses. Give it a long password that no other account has. Do not link GitHub, and do not create an API key or a CLI login.
2. Keep its password and its mailbox off the host.
3. Run the Blueprint sync that turns protection off for Staging and on for Development. If the sync [deploys Staging](../development/staging.md#deploys-outside-the-promotion), do a controlled promotion.
4. In the Render Dashboard, make sure that Development shows as protected.
5. Invite the account to the TailTag workspace with the Developer role. Never make it an Admin.

Production must be in a workspace that does not contain this account. Do not create Production in the current workspace while this account is a member.

### 2. Create the Clerk key and the Healthchecks.io check

1. In the Clerk Staging instance, create a secret key with the name `staging-simulator`. Do not use the key of the API.
2. Create a Healthchecks.io account on the free plan. Healthchecks.io is a service that expects a signal from each scheduled job. The host sends it only the start, the result, and the run ID of each night.
3. Create a check:

   | Setting | Value |
   | --- | --- |
   | Name | `staging-simulation` |
   | Schedule | Cron, `15 8 * * *`, UTC |
   | Grace time | 135 minutes |
   | When a paused check gets a ping | Ignore the ping, stay in the paused state |

4. Make sure that the check sends email to the owner. In the email settings of the account, turn on the daily reminder for checks that are down.
5. Copy the ping URL of the check. It is `https://hc-ping.com/` and a UUID. A person with this URL can report a false result.

### 3. Install the release

In the attended layout, the login `tailtag_sim` has root power through the `docker` group. If you have any doubt about that login or its key, build a new host first. This setup cannot remove what an intruder left as root.

First, finish the `bootstrap.sh` steps of the [host runbook](simulation-host.md#immutable-release-handoff) and its [selector manifest](simulation-host.md#one-time-setup). The release must contain `schedule-setup.sh`.

1. On your computer, export the image and the workspace archive of one `main` commit. Then print their hashes:

   ```sh
   shasum -a 256 "$TRANSFER/release.json" "$TRANSFER/workspace.tar.gz"
   ```

2. Copy `simulator.tar`, `release.json`, and `workspace.tar.gz` to `/srv/tailtag-simulator/incoming/` with `scp`.
3. Open the provider console as root. Copy the files to a directory that only root can read:

   ```sh
   umask 077
   WORK=$(mktemp -d /root/release.XXXXXX)
   cp /srv/tailtag-simulator/incoming/{simulator.tar,release.json,workspace.tar.gz} "$WORK"/
   sha256sum "$WORK"/release.json "$WORK"/workspace.tar.gz
   ```

4. Compare both hashes with the output of step 1. If one differs, stop. `release.json` holds the hash of `simulator.tar`, and the script checks it.
5. Install the release from the archive that you compared:

   ```sh
   mkdir "$WORK"/workspace
   tar -xzf "$WORK"/workspace.tar.gz --no-same-owner -C "$WORK"/workspace
   bash "$WORK"/workspace/tools/simulator/host/schedule-setup.sh "$WORK"
   ```

   It must print `PASS schedule-setup`. It ends each open session of `tailtag_sim`.
6. Remove the directory with `rm -rf "$WORK"`.

Do all six steps again for each new release, while the schedule is disarmed. The script refuses while a run or a recovery hold exists. If it fails later, the timer stays stopped until the script passes or the host restarts. A smoke run refuses to start while the script works. Old releases stay for rollback. To go back to one, run the script with the files of that release.

### 4. Store the credentials

Do these steps as root in the provider console. No command shows a secret.

The host has no TPM, which is a chip that holds encryption keys. systemd then keeps its encryption key in a root-only file on the same disk. The encryption stops the users other than root. Root, a snapshot, or a backup of the disk can read all three credentials. Keep the backups and snapshots of the host off.

1. Create the SSH key and encrypt it. The private key is never on a disk without encryption:

   ```sh
   umask 077
   KEYS=$(mktemp -d /dev/shm/key.XXXXXX)
   ssh-keygen -q -t ed25519 -N '' -C "tailtag-sim-standing" -f "$KEYS"/key
   systemd-creds encrypt --name=render-ssh-key "$KEYS"/key /etc/credstore.encrypted/tailtag-sim.render-ssh-key
   cat "$KEYS"/key.pub
   rm -rf "$KEYS"
   ```

2. Sign in to Render as the simulator account. Add the public key with the name `tailtag-sim-standing`. Never add it to the account of the owner.
3. Store the Clerk key and the ping URL. Each command asks for the value and hides it:

   ```sh
   systemd-ask-password -n "Clerk Staging key of the simulator:" | systemd-creds encrypt --name=clerk-secret-key - /etc/credstore.encrypted/tailtag-sim.clerk-secret-key
   systemd-ask-password -n "Healthchecks.io ping URL:" | systemd-creds encrypt --name=checkin-url - /etc/credstore.encrypted/tailtag-sim.checkin-url
   ```

4. Write the date in the private operator records. The credentials need [rotation](#rotate-the-credentials) within 90 days.

## Prove the host

Do this proof once, and again after a rebuild of the host. Record each result in #336.

1. Make sure that pool `host228` has 50 healthy identities with `task sim-pool-status POOL=host228`.
2. As root, make sure that the simulator key reaches Staging and not Development. Start a shell with the key for this test only, and set `STAGING` and `DEVELOPMENT` to the two `srv-` IDs:

   ```sh
   systemd-run --pty --uid=tailtag_run --setenv=STAGING="$STAGING" --setenv=DEVELOPMENT="$DEVELOPMENT" \
     --property=LoadCredentialEncrypted=render-ssh-key:/etc/credstore.encrypted/tailtag-sim.render-ssh-key bash
   for id in "$STAGING" "$DEVELOPMENT"; do
     ssh -F /dev/null -o IdentityAgent=none -o IdentityFile="$CREDENTIALS_DIRECTORY/render-ssh-key" \
       "$id@ssh.virginia.render.com" true && echo "reached $id"
   done
   ssh -F /dev/null -o IdentityAgent=none -o IdentityFile="$CREDENTIALS_DIRECTORY/render-ssh-key" \
     "$DEVELOPMENT@ssh.oregon.render.com" true && echo "reached $DEVELOPMENT"
   exit
   ```

   Compare the Virginia fingerprint with the [pinned one](simulation-host.md#render-session) before you accept it. Compare the Oregon one with the Render documentation. Compare both IDs with the Dashboard. Staging must print `reached`. For Development, the Oregon gateway must print `Permission denied`. Another error, such as a timeout, proves nothing.
3. Run a smoke test. It must pass.
4. Start a smoke test, and stop it during the run. Make sure that no container remains and that the recovery hold remains. Recover the run.
5. Do step 4 again, but restart the host in place of the stop.
6. Remove the simulator account from the Render workspace. A smoke test must now fail. Invite the account again, recover the run, and run a smoke test.
7. Get the second security review of the finished setup (AC31). It must have no open BLOCKER or HIGH finding.
8. Arm the schedule. Then, as root, enable the timer:

   ```sh
   systemctl enable --now tailtag-sim-nightly.timer
   ```

9. Watch one full night. It must pass, and Healthchecks.io must show a start and a success.
10. After that night, search the journal and the files of the host for the three credentials. For each credential, the first number proves that the search works, and it must not be `0`. The other two numbers must be `0`. The credential is in no argument and no output:

    ```sh
    for name in render-ssh-key clerk-secret-key checkin-url; do
      find_it() { grep -F -c -f <(systemd-creds decrypt --name=$name /etc/credstore.encrypted/tailtag-sim.$name - | grep -v -e '-----'); }
      systemd-creds decrypt --name=$name /etc/credstore.encrypted/tailtag-sim.$name - | find_it
      journalctl --no-pager | find_it
      find /srv/tailtag-simulator/runs /srv/tailtag-simulator/operator-state /var/lib/tailtag-simulator -type f -exec cat {} + | find_it
    done
    ```

    During a run, do the same with the output of `ps -ww -eo args e` and `docker inspect` for the run container.
11. Disarm the schedule for one night, and do not pause the check. Healthchecks.io must email the owner. Then arm it again.

## Replace the host

Only one host can have an active schedule. Two hosts use the same identity pool at the same time, so one of them fails and keeps a recovery hold.

1. On the new host, do the [setup](#set-up-the-schedule) with a new Render key and a new Clerk key. Do steps 1 to 5 and step 7 of the [host proof](#prove-the-host). Step 6 stops each host that uses the simulator account, so do it after step 3 of this list.
2. On the old host, disarm the schedule. As root, run `systemctl disable --now tailtag-sim-nightly.timer`. Make sure that no run is active or held.
3. On the new host, finish the host proof. Both hosts can use the same ping URL, because the old one no longer reports.
4. After the first full night passes on the new host, collect the evidence of the old host. Then, as root on the old host, run `rm /etc/credstore.encrypted/tailtag-sim.*`.
5. In Render, remove every key of the simulator account except the key of the new host. In Clerk, revoke the key of the old host. The deletion of a host does not revoke a key.
6. Run a smoke test on the new host. It must pass.
7. Delete the old host, and all its snapshots and backups.

## Rotate the credentials

Rotate both credentials at least every 90 days, after a suspected exposure, and around each tester round.

1. Disarm the schedule, and make sure that no run is active.
2. Remove every SSH key from the simulator account, and give the account a new password. A key that another person added then stops working. In Clerk, revoke the old `staging-simulator` key and create a new one.
3. Do [step 4 of the setup](#4-store-the-credentials) again. Each command replaces the old file.
4. Run a smoke test. It must pass. Then arm the schedule.

## Before a tester round

Do this before the first tester of [#547](https://github.com/TailTag-Game/tailtag/issues/547) signs in. A pause is not enough, because the credentials then stay valid while tester data is on Staging.

1. Disarm the schedule. As root, run `systemctl disable --now tailtag-sim-nightly.timer`.
2. Make sure that no run is active, held, or unfinished. Make sure that no simulation Convention is Active.
3. Remove every SSH key from the simulator account, and give it a new password. Then remove the account from the workspace.
4. Revoke the `staging-simulator` key in Clerk.
5. As root, delete both copies on the host:

   ```sh
   rm /etc/credstore.encrypted/tailtag-sim.render-ssh-key /etc/credstore.encrypted/tailtag-sim.clerk-secret-key
   ```

6. Pause the Healthchecks.io check.

Create new credentials only after the tester data is gone (#547 AC38 and AC42). Then invite the account and create a new Clerk key. Do [step 4 of the setup](#4-store-the-credentials) and run a smoke test. Last, arm the schedule, enable the timer, and resume the check.

## Review access twice a week

Do this review on the days of the evidence collection.

1. In the Render audit log, filter on the simulator account.
2. Look for a shell from another address, at a time with no run, or on another service than Staging.
3. Look for any other action of the account. It must do nothing but open shells on Staging.
4. If you find one, follow [If the host or a credential is compromised](#if-the-host-or-a-credential-is-compromised).

## If the host or a credential is compromised

Do these steps in order. Do not wait for proof.

1. In Render, remove the simulator account from the workspace. Then remove every SSH key of the account, and give it a new password.
2. In Clerk, revoke the `staging-simulator` key. If the AWS account can be compromised, also end its sessions and change its sign-in.
3. Redeploy Staging with a controlled promotion. An open shell ends with the old instance.
4. Rotate the [listed Staging values](simulation-host.md#trust-and-compromise) and the Clerk key of the API. A shell on Staging can read all of them.
5. In Clerk and in Staging, look for users and data that you did not create.
6. In Healthchecks.io, delete the check. [Create a new one](#2-create-the-clerk-key-and-the-healthchecksio-check) for the new host.
7. Delete the host and build a new one. Do not repair it.
8. If tester data was on Staging, decide if the testers must be told.

## Go back to attended runs

The scheduled layout does not support a [host operator session](simulation-host.md#host-operator-session) or another profile. To use one, restore the attended layout as root in the provider console:

1. Make sure that no run is active and that no recovery hold exists.
2. Delete the credentials as in [Before a tester round](#before-a-tester-round). Do this first. Step 3 adds the login to the `docker` group, which gives it root power.
3. Switch the directories:

   ```sh
   mv /srv/tailtag-simulator /srv/tailtag-simulator.scheduled
   mv /srv/tailtag-simulator.attended /srv/tailtag-simulator
   chown tailtag_sim:tailtag_sim /srv/tailtag-simulator
   usermod --append --groups docker tailtag_sim
   ```

To use the schedule again, delete `/srv/tailtag-simulator.scheduled` and do the [setup](#3-install-the-release) again. Collect the evidence of the attended runs first, because the setup does not merge it.

If you stop the schedule permanently, also set the Render protection back in `render.yaml`.
