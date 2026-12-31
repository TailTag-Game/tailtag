# External Staging simulation host

This runbook implements the [approved #228 contract](../specs/2026-10-08-external-simulation-host.md) and [implementation plan](../specs/2026-10-08-external-simulation-host-implementation-plan.md). The [native Staging proof](../specs/2026-10-10-external-simulation-host-staging-proof.md) records completed live normal, controlled-stop and public-path milestones; private provider inventory remains pending. Local implementation and offline verification alone do not establish live acceptance. Provisioning and Staging traffic require separate explicit authorization; do not close #228 until the external evidence below is collected. CI validates/builds only and never starts sustained load.

The Mac side of the host workflow (`sim-host-collect`, `sim-host-release-export`, `sim-host-release-load`) needs macOS or Linux on the maintainer machine; WSL works. It uses `fcntl` locks and walks evidence trees with directory descriptors. On native Windows these tasks print `FAIL  The simulation host workflow needs macOS or Linux (WSL works)` and fail. `sim-image` and the offline simulator tasks run natively on Windows. Runs start on the host itself, in a [host operator session](#host-operator-session).

[Scheduled simulations on the host](scheduled-simulations.md) describes the layout for runs with no person present (#336, ADR 0015). After its setup script runs on the host, that page replaces these parts of this one: the host operator session, the users, the file owners, the credential rules, and the `recovery-resolve` command. The other rules here stay in force.

## Host selection and private inventory

The approved host is an AWS Lightsail instance in Ohio (`us-east-2`). Staging runs in Render Virginia. The AWS account can use only Ohio, and a change of that is permanent. Latency from this host is not comparable with latency from the DigitalOcean host. On 12-27-2026 the maintainer approved this host to replace the DigitalOcean RIC1 host (2 vCPU, 4 GiB, US$0.052/hour). The maintainer deletes the DigitalOcean host after the new host passes the [host proof](scheduled-simulations.md#prove-the-host).

| Setting | Value |
| --- | --- |
| Plan | General purpose, 2 vCPU, 2 GB RAM, 60 GB disk, public IPv4, US$12/month |
| Image | Ubuntu 24.04 LTS, OS only, x86-64 |
| Address | Static IP, attached to the instance |
| Automatic snapshots | Off, because the disk holds the [three credentials](scheduled-simulations.md#4-store-the-credentials) |

The size comes from 45 recorded runs from 12-18-2026 to 12-27-2026. The workload container used at most 68% of one vCPU and about 150 MB of memory. The container limit is 2 CPUs and 1 GB, so the host keeps about 1 GB for itself. Docker refuses the CPU limit on a host with one vCPU.

Lightsail gives each vCPU of this plan a 20% baseline. A run above the baseline uses burst capacity, which the host collects while it is idle. A night takes 8 to 23 minutes. Before a much longer or heavier run, look at the burst capacity graph in the Lightsail console. Without burst capacity, the generator is slow, and Staging then looks slower than it is.

A larger plan, a paid add-on, another provider, or an automatic restart needs separate authorization.

Keep the owning account, billing owner, instance name, IP address, SSH key fingerprint, and firewall inventory in private operator records. Use key-only SSH access and the dedicated `tailtag_sim` owner account, which has no sudo access. Ordinary transfer, runtime and recovery commands use owner SSH. Gameplay and Clerk requests leave the container directly through public HTTPS, rather than through the maintainer bridge.

Bootstrap is secret-free. Its supported Docker packages are fixed, with no latest fallback:

| Package | Version |
| --- | --- |
| `docker-ce`, `docker-ce-cli` | `5:29.9.0-1~ubuntu.24.04~noble` |
| `containerd.io` | `2.4.1-2~ubuntu.24.04~noble` |
| `docker-buildx-plugin` | `0.38.0-1~ubuntu.24.04~noble` |
| `docker-compose-plugin` | `5.6.0-1~ubuntu.24.04~noble` |

Use the official signed Docker apt repository. Host control uses owner-local uv **0.9.17**, whose official amd64 archive SHA-256 is `0114d54f9aafd07516cf1cadfe72afa970f5fd293fbe82dd924b8a7b42c984d8`, and managed CPython **3.13.11** from that uv release's checksum-bound metadata. Ubuntu's system Python remains unchanged. Record installed OS/kernel, Docker, uv, Python and locked dependency versions. The [plan's pinned upstream sources](../specs/2026-10-08-external-simulation-host-implementation-plan.md#task-3-host-admission-artifacts-and-immutable-releases-u3) explain these choices; package availability is mutable and upgrades require a deliberate reviewed pin update between runs.

Disable disk-backed swap, kernel/process core dumps and terminal recording before credential entry. Verify `swapon --show` is empty, `ulimit -c` is zero in the operator session, and `/proc/sys/kernel/core_pattern` is exactly `|/bin/false`; Docker also applies core limit zero. Bootstrap disables `apport.service`, the crash reporter of Ubuntu, because it replaces the core pattern at each boot. After a restart of the host, make sure that the core pattern is still `|/bin/false`. The simulator refuses to run with another value. Host prepare/run require Linux amd64 and a nonroot owner. CI configures these same swap/core settings only on its disposable Ubuntu 24.04 runner so the real Linux admission/signal test runs without bypassing policy; it starts no hosted load. Do not run `script`, record a raw TTY, enable shell tracing around prompts, or retain unsanitized diagnostic transcripts. Docker uses logging driver `none`. Clerk secrets are hidden interactive inputs only; no arguments, environment variables, files or image layers carry them.

Render credentials exist on the host only during an attended [host operator session](#host-operator-session). During a session, the host holds one per-session SSH key that Render accepts. Nothing remains on the host outside a session. The [Render trust rules](#trust-and-compromise) cover a compromised host. The workload container runs as the same Linux user as the session. A separate container user is required before Production shares this Render account.

Keep a private SSH configuration, for example:

```sshconfig
Host tailtag-sim
    HostName <private-inventory-address>
    User tailtag_sim
    IdentityFile <private-key-path>
    IdentitiesOnly yes
    ForwardAgent no
    StrictHostKeyChecking yes
    UserKnownHostsFile <private-known-hosts-path>
```

Verify the host key fingerprint through the provider console or another independently trusted channel before adding it to known_hosts. `ssh-keyscan` alone does not authenticate a key. Protect configuration/key/inventory files with owner permissions. Do not bypass a changed key warning. Bootstrap turns off all forwarding for the owner with `DisableForwarding yes` (TCP, stream-local, agent and X11) and `PermitTunnel no`. TTY access stays on for the host operator session. Runs bind their bridge sockets locally on the host, so no session needs forwarding.

### Provider console and firewall

In this runbook, the provider console is the browser-based SSH client of Lightsail. It signs in as `ubuntu`, which has sudo. Run `sudo -i` for a root shell. This client signs in with a short-lived AWS certificate, so it needs no key on the host. Lightsail puts its default key in `/home/ubuntu/.ssh/authorized_keys` and `/root/.ssh/authorized_keys` of a new instance. Empty both files, and then make sure that a new browser session works. A stolen SSH key then gives no root access, and only a person with access to the AWS account can become root. Use MFA on that account, and create no long-lived AWS access key.

A new instance accepts SSH and HTTP from every address. Change its **Networking** tab:

1. Keep the SSH rule open to every IPv4 address. The address of the maintainer changes often, so the rule has no address limit.
2. Delete the HTTP rule.
3. Turn IPv6 networking off.
4. Attach the static IP. If Lightsail reports another request in progress, wait and attach the IP that it already created. An unattached static IP costs money.

Expose no application or bridge port.

Because every address can reach SSH, the key-only login is the protection. From another computer, make sure that the host refuses a password. This command must print `Permission denied (publickey)`:

```sh
ssh -o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive tailtag_sim@HOST_ADDRESS true
```

The firewall covers only the public address. Keep no other Lightsail instance in this account, and keep VPC peering off.

When you create the instance, add this launch script. It creates the operator login. Every local process can read a launch script, so never put a secret in it. Replace `PUBLIC_KEY` with the public SSH key of the maintainer.

```sh
(
set -eu
useradd --create-home --shell /bin/bash tailtag_sim
install -d -m 0700 -o tailtag_sim -g tailtag_sim /home/tailtag_sim/.ssh
echo 'PUBLIC_KEY' > /home/tailtag_sim/.ssh/authorized_keys
chown tailtag_sim:tailtag_sim /home/tailtag_sim/.ssh/authorized_keys
chmod 0600 /home/tailtag_sim/.ssh/authorized_keys
install -d -m 0700 -o tailtag_sim -g tailtag_sim /srv/tailtag-simulator /srv/tailtag-simulator/incoming
)
```

Before you store a credential, remove the preinstalled AWS Systems Manager agent. It runs as root, updates itself, and opens connections that the firewall does not cover. As root, run `snap remove --purge amazon-ssm-agent`. Then make sure that a new browser session works.

Do not use a snapshot to change the plan. It copies the stored credentials and the key that decrypts them. Build a new host instead.

## Immutable release handoff

Use a clean, verified contributor checkout and the locked simulator environment. Build for `linux/amd64` explicitly; source, dependency-lock hash, image ID and packaged files must verify. A dirty relevant source tree cannot produce an attributed release. Record the resulting immutable `sha256:<64hex>` image ID as `IMAGE_ID`; a tag is only a build convenience.

```sh
SIM_REPO_ROOT="$PWD"
task sim-image PLATFORM=linux/amd64
IMAGE_ID="$(docker image inspect --format '{{.Id}}' tailtag-simulator:local)"
umask 077
mkdir -p "$HOME/.local/state/tailtag-host-transfer"
TRANSFER="$HOME/.local/state/tailtag-host-transfer"
task sim-host-release-export IMAGE_ID="$IMAGE_ID" \
  ARCHIVE="$TRANSFER/simulator.tar" RELEASE="$TRANSFER/release.json"
```

After provisioning authorization and key verification, an administrator creates the owner-private host transfer directories in the trusted provider console as root. The existing `tailtag_sim` account must be present before bootstrap:

```sh
install -d -m 0700 -o tailtag_sim -g "$(id -gn tailtag_sim)" \
  /srv/tailtag-simulator /srv/tailtag-simulator/incoming
```

The owner transfers files through ordinary `tailtag-sim` SSH/SCP. Archive and metadata must be owner-only regular files (0600) owned by `tailtag_sim`, as required by bootstrap.

Release metadata is a closed schema-1 object containing only `schema_version`, `simulator_sha`, `dependency_lock_sha256`, `image_id`, `platform`, and `archive_sha256`. Keep the trusted local metadata alongside the archive. Transfer both with authenticated SSH/SCP to an owner-only incoming directory outside source/image. Record the trusted archive hash locally and compare it on the host before Docker loads anything:

```sh
shasum -a 256 "$TRANSFER/simulator.tar"
scp "$TRANSFER/simulator.tar" "$TRANSFER/release.json" tailtag-sim:/srv/tailtag-simulator/incoming/
ssh tailtag-sim 'sha256sum /srv/tailtag-simulator/incoming/simulator.tar'
```

The host's verified release loader independently compares the archive against trusted metadata before `docker load`, then verifies exact image ID, `linux/amd64`, packaged source SHA and dependency-lock hash. Never select execution by a mutable tag. Retain the previous approved immutable image and release metadata; do not prune them as part of the report budget.

Installed image/source verification has a shared 30-second deadline and captures at most 65,536 stdout bytes per external command; stderr is discarded. Its offline source container has a unique `tailtag-sim-source-<UUID>` name, no network, a read-only root, no extra capabilities and no Docker logging. Cleanup targets that exact probe with a separate five-second Docker removal deadline, and interrupted/cancelled verification cancels and joins its owned worker and client processes before returning failure. A preflight interruption or failed verification never launches the named workload. Archive save/load, `/app` copy and locked runtime sync commands each have a 300-second deadline; the stdout cap does not cap archive contents. Newly created copy containers likewise have exact task-owned names and bounded removal.

Initial source transfer runs a fixed stdlib copier inside the verified immutable image, with only the newly created empty owner-private runtime mounted writable. That offline container runs as the owner UID/GID with init, a read-only root, no network, dropped capabilities, no new privileges, no logging and core limit zero. It copies source bytes without following symlinks and omits only the top-level image `.venv`; the host validates copied hashes and paths before normalizing permissions or creating its own locked environment. A failed partial installation remains refused; installation never mounts or overwrites an existing approved release.

The bootstrap's first source probe uses the same finite 30-second/65,536-byte limits and exact named cleanup; it checks copied source hashes before runtime sync. Handled SIGINT/SIGHUP/SIGTERM and async cancellation stop verification and attempt bounded exact-resource cleanup. An unreachable Docker daemon or uncatchable SIGKILL can prevent confirmed removal. Preserve the failed attempt and inspect any remaining task-owned probe/copy containers by their exact names from host Docker inventory before later admission; do not claim cleanup or broadly kill/prune unrelated Docker resources.

The initial control runtime is installed by the secret-free repository-owned `tools/simulator/host/bootstrap.sh`, delivered from the same clean approved maintainer checkout. Hash it locally, transfer over the verified SSH connection and compare the host hash with the trusted local value before running it. Never download or execute a replacement script to work around a failed check.

```sh
shasum -a 256 tools/simulator/host/bootstrap.sh
scp tools/simulator/host/bootstrap.sh tailtag-sim:/srv/tailtag-simulator/incoming/bootstrap.sh
ssh tailtag-sim 'sha256sum /srv/tailtag-simulator/incoming/bootstrap.sh'
```

After comparing the hash with the trusted local value, an administrator executes the verified script in the trusted provider console as root:

```sh
bash /srv/tailtag-simulator/incoming/bootstrap.sh \
  --user tailtag_sim --root /srv/tailtag-simulator \
  --archive /srv/tailtag-simulator/incoming/simulator.tar \
  --metadata /srv/tailtag-simulator/incoming/release.json
```

Bootstrap installs the pinned OS/tools/SSH configuration, verifies archive hash and immutable image ID/platform, verifies packaged provenance inside that image, and copies `/app` into the owner release directory. It performs a standard-library-only `source.json` file-hash check before any locked host dependency sync, then runs the installed venv's `tailtag_simulator.provenance inspect` locally from that release directory. Bootstrap validates clean attribution, simulator SHA, dependency-lock hash and managed Python 3.13.11 from the actual installed runtime; it does not invoke a nested Docker installer. Root setup and nonroot owner runtime installation are distinct; the dedicated owner is in the Docker group and owns `root/tools/uv` and `root/releases/<simulator_sha>`. The simulator container never mounts the Docker socket.

For a later approved release, use the **previous verified release** to run `install-runtime`. Set `PREVIOUS_SIMULATOR_SHA` from the currently approved host release and `NEW_SIMULATOR_SHA` from the newly trusted incoming metadata. The new directory does not exist yet; do not select its Python before installation. This is separate from first-host bootstrap:

```sh
HOST_ROOT=/srv/tailtag-simulator
PREVIOUS_RELEASE="$HOST_ROOT/releases/$PREVIOUS_SIMULATOR_SHA"
HOST_PY="$PREVIOUS_RELEASE/.venv/bin/python"
cd "$PREVIOUS_RELEASE" || exit 1
"$HOST_PY" -m tailtag_simulator.host_release install-runtime \
  --archive "$HOST_ROOT/incoming/simulator.tar" \
  --metadata "$HOST_ROOT/incoming/release.json" \
  --root "$HOST_ROOT" || exit 1
SIMULATOR_SHA="$NEW_SIMULATOR_SHA"
cd "$HOST_ROOT/releases/$SIMULATOR_SHA" || exit 1
HOST_PY="$HOST_ROOT/releases/$SIMULATOR_SHA/.venv/bin/python"
```

`install-runtime` verifies the new trusted archive/source and performs locked no-dev sync. Select the new `SIMULATOR_SHA`, runtime and fresh prepare/run only after installation succeeds. Preserve the previous approved release for rollback; a failed installation does not change the selected release or authorize traffic.

Bootstrap prints the exact installed host Python path and records package/uv/Python versions in `/srv/tailtag-simulator/tools/versions.txt`. Incoming archive/metadata must remain readable by the dedicated owner. No repository clone, GitHub credential, Render credential or maintainer home directory is transferred. Installation failures prevent host readiness; a local bootstrap review does not establish that installation on an unprovisioned VM succeeded.

## Profiles and run supervision

The checked-in profile wrappers have exactly `scenario_id`, `scenario_version`, `seed`, and `configuration`. They are preparation examples, with pool `host228`: select an already provisioned, approved Staging synthetic pool in a private copy before prepare. Do not edit the manifest after preparation or put pool/credential inventory in the repository.

| Profile | Population | Traffic | Seed |
| --- | --- | --- | ---: |
| `tools/simulator/host/normal-profile.json` | 2 normal + 2 popular owners; 8 casual + 8 active attendees; one fursuit per owner | baseline convention-v2, active mode, ten actors for 140 seconds | 22801 |
| `tools/simulator/host/stop-profile.json` | 1 normal + 1 popular owner; 1 casual + 1 active attendee; one fursuit per owner | baseline convention-v2, active mode, two actors for 120 seconds | 22802 |

The [operations guide](simulation-operations.md#profile-assumptions) lists the further committed cadence profiles: `smoke-profile.json` (`journeys` v1, seed 0, seven identities), the four `nightly-*-profile.json` family profiles, `weekend-profile.json`, and the one-time `expiration-profile.json`. The expiration profile requires `expiration-safety.json`. Host admission accepts that file's raised ceilings only for the closed expiration shape: `convention-baseline` v2, `domain_case: expired`, at most two identities, and up to 46,800 s of execution. Journeys manifests run through the same bridge with a fixed seven-identity partition and the `inspect` reconciliation operation.

Traffic uses existing finite scheduler semantics, so realized starts, concurrency and completion can differ from the target. Both profiles cap ordinary in-flight requests at ten. The normal profile explicitly sets `configuration.limits.attempts=9000`: this is a per-request execution attempt budget, not a ten-requests-per-second target. Its active mode selects ten actors; each journey can issue multiple requests. The approved `limits.generation_seconds=360` includes owner preparation and scheduling overhead around the 140-second traffic schedule. It is a ceiling, not a six-minute traffic schedule; request and safety budgets are unchanged. `host/safety.json` is a separate safety policy: 900 seconds for setup/execution and 600 seconds shared finalization reserve, 10,000 public execution attempts, 1,000 finalization attempts and at most 50 identities. The 140-second traffic window therefore has setup/drain margin; it is not the entire wall-runtime budget. A reserved control request slot is additional to the ten ordinary requests. Host admission refuses limits beyond 50 identities, ten actors/in-flight requests or 900+600 seconds; health, lease renewals and RPC activity never renew those deadlines.

Shared Staging setup waits asynchronously for four seconds between completed identity attempts, including failed attempts, before the next identity lookup and fresh single-use ticket mint. Each identity receives only one attempt. There is no initial or trailing wait. Twenty identities add 76 seconds of setup waiting; the workload window, scheduling, request budgets, deadlines, lease TTL and finalization reserve remain unchanged. Host lease renewal continues during the wait, and cancellation, deadline or target veto still stops setup under existing recovery rules. Renewal tolerates up to two consecutive transient heartbeat relay failures and retries each on the next 60 s tick. A third consecutive failure, or a reply that shows a lost lease, ends the run with `FAIL_LEASE`.

The native diagnostic run observed HTTP 429 at `frontend_sign_in` for the final five identities. [Clerk's system limits](https://clerk.com/docs/guides/how-clerk-works/system-limits) document an IP-based frontend limit and a CreateSignIn `/v1/sign_ins` limit of five requests per ten seconds. The simulator uses the legacy `/v1/client/sign_ins` route, so its precise rejecting limiter/window remains unknown. Four-second spacing is a conservative mitigation. Both subsequently authorized native milestones completed setup without a 429; see the [live proof](../specs/2026-10-10-external-simulation-host-staging-proof.md). These observations do not establish the unidentified provider limit or guarantee future admission. A subsequent 429 remains a setup failure and requires targeted provider-limit investigation before another workload.

Each workload runs in a [host operator session](#host-operator-session). `host_operator prepare` verifies the current public Staging identity twice, resolves configuration and safety, validates the release metadata, generates a fresh UUID and writes an owner-only manifest without changing Staging. `host_operator run-local` then runs `host_runner prepare`, binds the run's bridge sockets, runs `host_runner run` as a child process, and resolves the hold with the bridge receipt. A manifest UUID is used once. Each workload needs a fresh `prepare`. The bridge invokes only the fixed pool, fixture and inspection relays. Setup authority is finite: one allocation, one provision attempt, the exact manifest pool, run and index partitions, and bounded inspection and terminal operations. A target mismatch permanently revokes the bridge, including cleanup and release.

`sim-host-release-export` invokes `host_release export --image --archive --metadata`. `sim-host-release-load ARCHIVE=path RELEASE=path` invokes the same verified `load --archive --metadata` implementation on a machine with Docker. `task sim-host-bootstrap-check` checks Bash syntax without running bootstrap, and is part of `task sim-check`.

The Linux runner holds a whole-host exclusive lock through work and evidence finalization, and creates a durable recovery hold before external work. An overlapping invocation or unresolved hold refuses admission; do not steal a lock or kill an unknown process. Hard host/process failure may leave only the last durable snapshot with unfinished fixtures and unreleased or expired leases, so use the exact-run recovery procedure below even after a reboot. Container name is exactly `tailtag-sim-<UUID>`, but supervision identifies the new container by its full 64-character lowercase-hex CID persisted in supervisor-private `control/container.cid`. This must be a fresh Docker-created, single-link owner-only regular file for the current invocation; validated creation proves that invocation owns the CID before metadata inspection. Normal admission and success additionally require Docker inspection to match `Id` to the stored CID, `Name` to `/tailtag-sim-<UUID>`, `Image` to the manifest's immutable image ID, and `Config.Labels["tailtag.run_id"]` to the exact run UUID. Runtime inspection/stats/signals/wait/removal use that owned CID. If initial metadata inspection fails after launch, the supervisor still attempts bounded SIGINT/wait/SIGKILL cleanup of its freshly owned CID and preserves uncertainty with a hold; inspection failure cannot authorize abandoning its Python process. Unknown or missing CID evidence in a name collision grants no container action. The manual stop CLI requires the complete stored-CID/metadata binding before SIGINT; a mismatched persisted manual-stop record grants no action against that container. Its convention invocation uses `--host-manifest /manifest.json --host-socket-dir /bridge` and the manifest family/pool/version/seed. It omits `--config` and `--safety-config`, so the existing CLI consumes the immutable manifest configuration and safety directly; no competing runtime copy is accepted. It runs direct Python with Docker init, nonroot host UID/GID, core limit zero, no restart and no Docker logging. Only `runs/<UUID>/rpc` and the exact control manifest are mounted read-only; only `runs/<UUID>/reports` is writable. Supervisor control, Docker socket, SSH agent and maintainer credential directories are never mounted.

The attached Docker client has its own process session and uses `--sig-proxy=false`, while retaining inherited terminal descriptors for hidden input. The supervisor controls workload signals explicitly by owned CID; terminal process-group HUP cannot bypass graceful SIGINT by Docker's default signal proxy.

The supervisor polls health every five seconds, allowing two seconds per request. Thirty seconds since its last fresh live response permanently latches supervision loss and sends SIGINT to that owned container's Python process. Recovery of health does not resume traffic. Operator SIGINT, SIGTERM or SIGHUP and the execution deadline revoke workload liveness. Terminal recovery remains bounded when transport survives. After finalization allowance plus ten seconds, the supervisor kills only the owned task container and records hard-stop uncertainty; child exit is never proof of remote rollback.

## Host operator session

A host operator session runs an attended run from the host itself. The bridge, the Render relays and the host runner run as `tailtag_sim` in one tmux session, with no SSH between them. The maintainer can disconnect, and the run continues. The [trust rules](#host-selection-and-private-inventory) above apply.

### Render session

Staging runs on Render since 2026-10-30 (#409). The relays need one Render credential on the host: a per-session SSH key. The relays run plain `ssh` to the Virginia gateway `ssh.virginia.render.com` (ADR 0012) and pin the gateway host key `SHA256:NCpSwboPnqL/Nvyy2Qc8Kgzpc3P/f3w5wDphhc+UZO0` in code. The host holds no Render CLI, no CLI login and no API key. `run-local` refuses to start in any of these cases:

- `RENDER_API_KEY` or `RENDER_CLI_CONFIG_DIR` is set.
- `~/.render/cli.yaml` exists. That file is the Render CLI login.
- A `render` program is in the tools directory or in the relay path.

### One-time setup

Do these steps once, and again after each new release.

1. Make sure that 2FA is on for the maintainer's Render account.
2. On the host, install go-task 3.54.0 into `/srv/tailtag-simulator/tools/bin`. Check it against the pinned SHA-256 in `.github/actions/install-go-task/action.yml`.
3. Append the output of `task --version` and the SHA-256 of the `task` binary to `/srv/tailtag-simulator/tools/versions.txt`. Bootstrap rewrites that file, so append them again after any bootstrap.
4. On the host, install the selector manifest at `~/.config/tailtag/staging-clean-rebuild-targets.json` with mode 0600. It holds six keys: the five `rebuild_*` identifiers that `validate_selectors` reads, and `render_staging_api_service_id`. Copy those keys from the maintainer's own manifest, and no others. The Render relays refuse to run without the Render key.
5. Use a release and a workspace from #459 or later. Earlier releases do not work with Virginia Staging. On the Mac, create the workspace archive from a clean checkout of the installed release SHA:

   ```sh
   git archive --format=tar.gz -o "$TRANSFER/workspace.tar.gz" "$SIMULATOR_SHA"
   shasum -a 256 "$TRANSFER/workspace.tar.gz"
   ```

6. Copy the archive to `/srv/tailtag-simulator/incoming/` with scp. On the host, install the workspace from the release directory:

   ```sh
   HOST_ROOT=/srv/tailtag-simulator
   cd "$HOST_ROOT/releases/$SIMULATOR_SHA" && .venv/bin/python -m tailtag_simulator.host_release install-operator \
     --archive "$HOST_ROOT/incoming/workspace.tar.gz" --archive-sha256 "$ARCHIVE_SHA256" \
     --source-sha "$SIMULATOR_SHA" --root "$HOST_ROOT"
   ```

   The command makes sure that the archive digest matches and that the SHA names an installed release. It extracts into `operator/<sha>` with private modes, then runs a locked `uv sync` of `services/api`. Any failure leaves no workspace.

7. On a host bootstrapped before forwarding was turned off, apply the new sshd policy once from the trusted provider console as root. Bootstrap writes the same file on a new host.

   ```sh
   printf 'Match User %s\n    DisableForwarding yes\n    PermitTunnel no\n    PermitTTY yes\nMatch all\n' tailtag_sim > /etc/ssh/sshd_config.d/90-tailtag.conf
   sshd -t && systemctl reload ssh
   ```

   If `sshd -t` fails, do not reload. Report the error.

8. Make sure that `command -v render` prints nothing and that `~/.render` does not exist.
9. Run `ls -la ~/.ssh`. It must hold no private key: only `authorized_keys`, and `config` if it exists.

### Session start

Run these steps in order, in a new SSH login as `tailtag_sim`. Do not start a session unless the Render Dashboard is reachable from a second device, because the Dashboard is the [kill switch](#kill-switch).

1. Run `tmux new-session -s operator`. Do not use tmux `pipe-pane` or any session logging.
2. Run `umask 077`, and turn off shell history with `set +o history`.
3. Make sure that `swapon --show` is empty, `ulimit -c` is 0, and `/proc/sys/kernel/core_pattern` is `|/bin/false`.
4. Make sure that systemd-logind `KillUserProcesses` is false, so tmux survives an SSH logout.
5. Choose the key location. Create an owner-only test file in `/dev/shm`, detach tmux, log out of SSH, log in again and reattach. If the file is still there, keep the key in `/dev/shm`. If it is gone, keep the key in the owner-only workspace instead, and remove it with `shred -u` at session end.
6. Run `export PATH="/srv/tailtag-simulator/tools/bin:$PATH"`. Do not set any `RENDER_` variable.
7. Run the first negative control (#411 AC9). No `Host ssh.virginia.render.com` block exists yet, so ssh offers its default keys:

   ```sh
   cd "/srv/tailtag-simulator/operator/$SIMULATOR_SHA"
   printf '%s' '{"operation":"status","pool":"host228","arguments":{}}' \
     | UV=/srv/tailtag-simulator/tools/uv task -s api-sim-pool-ssh
   ```

   The relay must print `FAIL_LAUNCHER`. If it prints `PASS`, a default key on the host can reach Render. Stop and find that key.
8. Generate an ed25519 key with the comment `tailtag-sim-<date>` in the chosen location.
9. Add a `Host ssh.virginia.render.com` block to `~/.ssh/config` with `IdentityFile` set to that key, `IdentitiesOnly yes` and `ForwardAgent no`. The relays bring their own pinned host key, so `known_hosts` needs no entry.
10. Run the command from step 7 again. The new key is not on Render yet, so the relay must print `FAIL_LAUNCHER`.
11. In the Render Dashboard, open Account Settings, then SSH Public Keys. Remove any leftover key whose name starts with `tailtag-sim-`. That prefix is reserved for session keys. Add the session public key with the name `tailtag-sim-<date>`.
12. Run the command from step 7 again. It must print `PASS` and an `instance` value. Record all three results.
13. Run workloads as in [Running a workload](#running-a-workload).

### Running a workload

Prepare and run each workload from the release directory. The workspace holds the committed profiles with private modes.

```sh
HOST_ROOT=/srv/tailtag-simulator
RELEASE_DIR="$HOST_ROOT/releases/$SIMULATOR_SHA"
WORKSPACE="$HOST_ROOT/operator/$SIMULATOR_SHA"
STATE="$HOST_ROOT/operator-state"
install -d -m 0700 "$STATE" "$STATE/manifests"
cd "$RELEASE_DIR"
.venv/bin/python -m tailtag_simulator.host_operator prepare \
  --profile "$WORKSPACE/tools/simulator/host/smoke-profile.json" \
  --safety-config "$WORKSPACE/tools/simulator/host/safety.json" \
  --release "$RELEASE_DIR/release.json" --output "$STATE/manifests/smoke-1.json"
.venv/bin/python -m tailtag_simulator.host_operator run-local \
  --manifest "$STATE/manifests/smoke-1.json" --host-root "$HOST_ROOT" \
  --workspace "$WORKSPACE" --tools "$HOST_ROOT/tools" --state-dir "$STATE"
```

`run-local` always uses Render. It also refuses to start unless stdin and stdout are terminals. It refuses unless the workspace and the tools are complete. It writes `<UUID>.used.json` and `<UUID>.bridge.json` in the state directory, and `sim-host-collect` copies them with the run. Enter the Clerk Staging secret at the hidden prompt. Each workload needs a fresh `prepare` and a new manifest.

### Session end

The session end is mandatory after any exit, including a crash or a reboot.

1. In the Render Dashboard, remove the session key `tailtag-sim-<date>`.
2. With the key file and the `Host` block still in place, run the command from step 7 of the session start. It must print `FAIL_LAUNCHER`. If it prints `PASS`, the key is still on Render. Remove it again, and repeat this step.
3. If the private key still exists, run `shred -u` on it. Remove the public key.
4. Remove the `Host ssh.virginia.render.com` block from `~/.ssh/config`.
5. On the Mac, open the SSH Public Keys page in the Dashboard. Make sure that no `tailtag-sim-` key remains.

### Kill switch

To stop a session's authority from anywhere, remove the session key in the Render Dashboard. The gateway then refuses the key, and every later relay fails with `FAIL_LAUNCHER`. Removal does not end a connection that is already open. Each relay is one call with its own timeout, so an in-flight relay can finish, but nothing stays connected past that timeout. The run fails with `FAIL_LEASE` after three failed heartbeats, and its hold stays in place. If the relays fail fast, this takes about three minutes. If they hang until the 180 s launcher timeout, it takes up to about twelve minutes. Recover the held run from the Mac with the [recovery procedure](#recovery-and-refusal-handling). With access to the host, reattach tmux and press Ctrl-C, or use the controlled stop below.

### Trust and compromise

The session key opens a shell on every Render service that the maintainer's account can reach by SSH, in every workspace. That includes Render Development, and Production once it exists. Production must not be created in this Render account until host sessions are reviewed again (#316 C8). It must also be in a workspace that does not contain the Render account of the simulator (ADR 0015).

A shell on the Staging instance can read every Staging service variable. The host also holds the Clerk Staging secret key in memory during a run. If the host is compromised during a session, remove every `tailtag-sim-` key in the Dashboard. Then rotate the Clerk Staging secret key and these Staging values:

- the database password in `DATABASE_URL`
- `DJANGO_SECRET_KEY`
- `MEDIA_STORAGE_ACCESS_KEY_ID` and `MEDIA_STORAGE_SECRET_ACCESS_KEY`
- `SENTRY_DSN`
- the nine #410 reset values, with a new pinned digest

The key also reaches Development, so rotate the same values there. It also reaches every SSH-enabled service in the other workspaces of the account, so rotate their secrets too.

### Detection window

Each run pins one Render instance. The first relay reply names the instance, and every later relay must reach it. A restart or a redeploy replaces the instance, and the relays then fail closed. But a replaced instance keeps accepting ssh for about 3.5 minutes (#411 G12). So a restart or a same-SHA redeploy in the last 3.5 minutes of a run is not detected. Do not restart, redeploy or promote Staging during a run. Record this limit with each load run that serves as parity evidence.

## Observation and controlled stop

For the authorized normal run, observe host Docker CPU/memory and Linux CPU steal, report realized active/in-flight peaks and scheduling lag, and observe existing Staging Render/Sentry evidence. The companion samples CPU/memory percentages and the cumulative Linux CPU-steal tick counter; retain its actual units, rather than label raw ticks a percentage. Record offered/admitted/skipped/completed work from the report alongside these observations. Record unavailable evidence explicitly; automated backend saturation monitoring is unavailable. Generator saturation or resource failure requires investigation and separate resizing authorization before larger work. Do not equate an offered actor count or a single VM run with backend capacity.

For the separately authorized small stop run, prepare `stop-profile.json` into a new manifest and have a second SSH session ready before you start `run-local`. Interrupt promptly after setup with Ctrl-C in the operator tmux pane, or with the host stop command. Do not wait for a chat response during the finite traffic window. In that new host session, set `SIMULATOR_SHA` and canonical `RUN_ID` from the original trusted manifest, then establish the release cwd and absolute Python explicitly:

```sh
HOST_ROOT=/srv/tailtag-simulator
cd "$HOST_ROOT/releases/$SIMULATOR_SHA" || exit 1
HOST_PY="$HOST_ROOT/releases/$SIMULATOR_SHA/.venv/bin/python"
"$HOST_PY" -m tailtag_simulator.host_runner stop \
  --root /srv/tailtag-simulator --run-id "$RUN_ID"
```

SIGINT uses the existing `interrupted`, nonzero report semantics. The watchdog records `supervision_lost` in companion evidence, not as a new schema-4 abort reason. For an observed resource-saturation event, explicitly request the existing resource abort instead. In a trusted host session, set `RUN_ID` and `IMAGE_ID` from the original manifest, verify supervisor-private CID-file ownership/mode/link count, then verify the exact Docker tuple before sending SIGUSR1 to that CID:

```sh
HOST_ROOT=/srv/tailtag-simulator
CID_PATH="$HOST_ROOT/runs/$RUN_ID/control/container.cid"
test ! -L "$CID_PATH" || exit 1
test "$(stat -c '%a:%u:%h:%F' "$CID_PATH")" = "600:$(id -u):1:regular file" || exit 1
CID="$(cat "$CID_PATH")" || exit 1
[[ "$CID" =~ ^[0-9a-f]{64}$ ]] || exit 1
ACTUAL="$(docker inspect --format '{{.Id}} {{.Name}} {{.Image}} {{index .Config.Labels "tailtag.run_id"}}' "$CID")" || exit 1
test "$ACTUAL" = "$CID /tailtag-sim-$RUN_ID $IMAGE_ID $RUN_ID" || exit 1
docker kill --signal=USR1 "$CID"
```

Use only the canonical UUID and immutable image ID from the trusted manifest; if any CID-file or tuple check fails, keep the manual hold and investigate rather than signal by name. SIGUSR1 must reach Python through init and records `resource_saturation`; it is distinct from manual interruption and does not measure saturation. Keep the relevant resource observation separately. Neither stop mode can produce a passing workload report. Wait for bounded finalization and inspect acknowledged fixture/session/lease recovery before another workload. Every failed, interrupted or otherwise nonzero runner keeps its manual recovery hold, even when the bridge acknowledged release; complete the exact-run manual checks and resolution below before a new run.

## Recovery and refusal handling

An attempted identity that fails during SETUP emits one bounded diagnostic line:

```text
DIAG setup index=15 step=frontend_sign_in failure=http status=429 elapsed=lt_1s
```

The index is the leased pool slot, not a provider identity. Steps and failure categories are fixed labels; HTTP status is a bounded number or `none`, and elapsed time is a coarse monotonic bucket (`lt_1s`, `lt_5s`, `lt_10s`, `ge_10s`, or `unknown`). A nested token failure keeps its token-step attribution. Diagnostics contain no credentials, provider IDs, URLs, response bodies, headers or exception text. Diagnostics themselves do not retry a ticket or request or establish recovery authority; setup pacing is the separate fixed wait described above. An unknown result remains unknown; use the observed failing step to investigate before another workload. Successful or unattempted identities emit no diagnostic.

A report PASS, validated report, clean-looking pool, expired lease, process exit or old hold timestamp cannot clear a recovery hold. Allocation/provision attempts are reserved before dispatch; a lost acknowledgement may mean the remote operation committed. Never retry allocation/provision on the same session or race cleanup/retention/release against a mutation that may still commit. Preserve uncertainty and settle the exact run manually. A pinned-target mismatch requires investigation before any further TailTag recovery action; do not substitute the new deployment tuple for the original receipt.

From the maintainer's existing trusted environment, independently verify current Staging `/health/identity` using the target check and compare its exact source/deployment/environment tuple with the held manifest. Existing relays independently verify provider and deployed target too. Confirm all bridge-owned mutating operations have settled remotely, including any indeterminate provision. Preserve report/companion evidence and inspect the exact retained/unfinished run, then use the existing commands:

```sh
task sim-retained
task sim-pool-status POOL="$POOL"
task sim-cleanup POOL="$POOL" RUN_ID="$RUN_ID"
task sim-pool-status POOL="$POOL"
```

Set `POOL` and canonical `RUN_ID` from the original trusted manifest before these commands, not an assumed example value. `sim-cleanup` accepts retained/provisioned runs and readmits the run's quarantined identities only after verified clean. It does not accept a cleaned/failed row; do not reinterpret that refusal as proof that a lost provision never committed. `FAIL_ATTRIBUTION`, `FAIL_VERIFY`, `FAIL_TARGET`, `FAIL_STORAGE`, `FAIL_LIMIT` or other failure requires investigation, not host hold removal. After storage failure the documented exact-run cleanup may be retried; setup authority remains closed. Existing independent Clerk session closure must also be acknowledged or uncertainty retained.

Set `REPAIRED_INDEX` only from the exact-run verified repair record. Only if an identity remains independently quarantined after verified repair/cleanup, use the existing explicit per-index recovery and recheck pool status:

```sh
task sim-pool-readmit POOL="$POOL" INDEX="$REPAIRED_INDEX"
task sim-pool-status POOL="$POOL"
```

Readmission alone removes no fixtures and cannot establish cleanup. Review the [existing cleanup failure/recovery semantics](../../tools/simulator/README.md#run-lifecycle) before this step.

Completion is deliberately two-phase. The attached runner can exit 0 only with a present schema-valid report whose exact run, clean simulator/lock attribution and pinned backend identity match the manifest and whose `outcome` is `passed`; container exit 0 alone cannot pass. Missing, malformed, misattributed or nonpassing evidence makes the runner fail and preserves its hold. It records available validated completion evidence in `runs/<UUID>/host.json` and leaves `recovery-hold.json` in place. For nonpassing runs, report target identity differences do not discard host evidence: `evidence.report_attribution` is `matched` when both starting and safety identities match the manifest, `mismatched` when both are available but either differs, and `unavailable` when either identity or the report is absent. Report schema, exact run and clean simulator/lock attribution remain mandatory when a report is present; validation or storage failure may leave only the last durable snapshot, manifest and hold. After the runner child exits, `run-local` revokes workload authority, joins its owned mutations, fsyncs `<UUID>.bridge.json` in the operator state directory, and derives the trusted recovery receipt. Only after runner exit 0 does it send a `released` or `no_mutation` receipt on stdin to a local `host_runner recovery-resolve --root ABSOLUTE_PATH --run-id UUID --receipt -`. Host resolution records `control/recovery.json` and clears only the exact matching hold. Outer operator exit 0 requires runner exit 0, no operator interruption/deadline breach, settled bridge recovery and a successful separate resolution exit 0. A runner exit 0 or passing report alone is insufficient. Failed/interrupted/nonzero runners retain a manual hold even if the bridge receipt says `released`; automatic receipt resolution is not attempted for those outcomes.

The trusted receipt's exact shape is `{schema_version:1, run_id, backend_identity, disposition}`. `released` derives only from acknowledged bridge lease release; `no_mutation` only when no mutating dispatch started; every unresolved case is `held`. The UUID and backend tuple must match the original manifest. The simulator's report/RPC reply cannot supply this authority, and the container never mounts the receipt directory.

For manual resolution, after the original target and exact-run recovery checks above have established settled fixture/session/lease state, the maintainer explicitly prepares an owner-private receipt tied to that original tuple, transfers it by verified SSH into the run's supervisor-only control directory, and resolves only that run. In this separate host session, set `SIMULATOR_SHA` and canonical `RUN_ID` from the original trusted manifest and establish its release cwd/Python again:

```sh
HOST_ROOT=/srv/tailtag-simulator
cd "$HOST_ROOT/releases/$SIMULATOR_SHA" || exit 1
HOST_PY="$HOST_ROOT/releases/$SIMULATOR_SHA/.venv/bin/python"
"$HOST_PY" -m tailtag_simulator.host_runner recovery-resolve \
  --root /srv/tailtag-simulator --run-id "$RUN_ID" \
  --receipt "/srv/tailtag-simulator/runs/$RUN_ID/control/recovery.json"
```

`--receipt PATH` reads an owner-private file; `--receipt -` reads bounded JSON from trusted stdin. Automatic delivery uses stdin after runner completion and never asks the container for a receipt. For manual file delivery, copy only the maintainer-validated receipt into the supervisor control directory and run the command as its owner. Do not fabricate `no_mutation` from absence of a report or `released` from a lease timeout. Missing, mismatched, held or unacknowledged recovery evidence preserves the hold. Investigate retained/unfinished state, acknowledge verified cleanup and lease/session settlement, finalize evidence, and only then admit a new UUID. Do not delete holds by hand or automatically resolve them at startup.

Invalid profile/manifest/release, reused UUID, unsafe/symlinked/foreign paths, missing hidden TTY, unverified host key, target mismatch, overlap, recovery hold or inadequate storage all refuse execution. Capacity/privileged-operation exhaustion, supervision loss, stage/report write failure and safety stops cannot produce PASS. Read only sanitized stage/companion output; do not enable raw diagnostics to work around a refusal.

## Artifacts, retrieval and maintenance

Owner-only run directories contain `runs/<UUID>/reports/<UUID>.json`, fixed sanitized `runs/<UUID>/reports/stages.log` (at most one MiB), and supervisor-owned `runs/<UUID>/host.json`. `control/manifest.json`, `control/recovery.json`, `control/container.cid` and `recovery-hold.json` stay outside the container-writable report mount. The runner also writes a non-authoritative `runs/<UUID>/control/health.json` (per-check health counts, longest gap between live replies and the last 64 failed checks) for any run that reached supervision; read it over ssh when diagnosing a `supervision_lost` stop. It is not part of `host.json` and is not collected, and a failure to write it changes no outcome. The operator's local `<state>/<UUID>.bridge.json` records the bridge's own `health` counters and the first `revocation` cause. Its `heartbeat` field records failed heartbeats as non-authoritative diagnostics. Reports/companion are retained 30 days and stage logs seven days, so collect evidence at least every six days. The aggregate report/log/companion budget is one GiB; each admitted run reserves 32 MiB within both that budget and free filesystem space. During execution, budget/write failures stop work and prevent PASS. Only expired completed-run artifacts are pruned. Active or recovery-held evidence is never pruned or used as expendable storage; resolve its hold explicitly. When admission is storage-blocked, the maintainer owns hash-verified export and exact-run recovery; prune only eligible expired completed evidence, then rerun admission. Do not delete held/live evidence or expand the paid host automatically. Images and rollback releases have their separate lifecycle.

For routine operation, `task sim-host-collect HOST=tailtag-sim HOST_ROOT=/srv/tailtag-simulator RELEASE=path ARCHIVE=path` runs a read-only `host_runner inventory` on the host, copies every settled, not-yet-collected run with size and SHA-256 verification, validates and evaluates it, and never writes to the host or resolves holds; see the [operations guide](simulation-operations.md#collection-and-evaluation). The manual procedure below remains valid for a single run.

Retrieve selected evidence through verified SSH to an owner-private maintainer archive. Enumerate exact files for the selected UUID; do not copy runtime credential/configuration directories. Capture a SHA-256 inventory on the host, transfer those same report/stage/companion files, and verify hashes locally. For example, after verifying the original canonical UUID and filenames:

```sh
ssh tailtag-sim "sha256sum /srv/tailtag-simulator/runs/$RUN_ID/reports/$RUN_ID.json /srv/tailtag-simulator/runs/$RUN_ID/reports/stages.log /srv/tailtag-simulator/runs/$RUN_ID/host.json"
scp "tailtag-sim:/srv/tailtag-simulator/runs/$RUN_ID/reports/$RUN_ID.json" "$TRANSFER/"
scp "tailtag-sim:/srv/tailtag-simulator/runs/$RUN_ID/reports/stages.log" "$TRANSFER/"
scp "tailtag-sim:/srv/tailtag-simulator/runs/$RUN_ID/host.json" "$TRANSFER/"
shasum -a 256 "$TRANSFER/$RUN_ID.json" "$TRANSFER/stages.log" "$TRANSFER/host.json"
task sim-report-validate REPORT="$TRANSFER/$RUN_ID.json"
```

Keep each milestone in its own owner-private archive directory with original manifest, release metadata, hash inventory and bounded observations; avoid overwriting another run's `host.json`. Validate using the recorded simulator revision/release, rather than assuming the current validator is compatible. Preserve original reports when rolling back.

Patch Linux/Docker and deliberately update pins only between runs after all workload processes end and holds are investigated. Record old/new installed versions and reverify host prerequisites and offline wiring before the next authorized live run. For rollback, select the previous approved immutable image/release, verify its original archive/source/lock/platform again, use its matching host runtime, then prepare a fresh manifest. Do not retag a running workload, reopen its manifest, overwrite its reports, or remove the retained previous image as general cleanup.

## Backend context for performance evaluation

Use this after a normal run, once its report and `host.json` have been retrieved
into the milestone archive. Evaluation is offline. Run it on the maintainer machine
from a checkout of the merged simulator, not on the host:

```bash
task sim-report-evaluate REPORT="$ARCHIVE/<run-uuid>.json" \
  HOST_COMPANION="$ARCHIVE/<run-uuid>/host.json" CONTEXT="$ARCHIVE/<run-uuid>.context.json"
```

The companion turns the execution context into `external_host:linux/amd64` and
supplies peak Docker CPU and memory and the CPU-steal tick delta, in their recorded
units.

A companion that records a stop, a hard stop, a non-zero container exit, or an
unmatched report attribution makes the evaluation `not_evaluated`. Keep the
companion exactly as written; never edit it to change that result.

Before evaluating, the operator may fill in the optional context file. Use the
evaluation window printed in the summary, which is the report's UTC start and end.
Filter by the report's backend `source_sha` and the Sentry release, and record one
closed value per signal:

| Signal | Where to look | Reference |
| --- | --- | --- |
| `http_5xx` | `tailtag.http.server.requests` with `http.response.status_class` `5xx`, by `http.route` | [service signals](backend-service-signals.md) |
| `server_latency` | Sentry trace p95 by transaction for the routes in the simulator README's operation table | [service signals](backend-service-signals.md) |
| `db_connections` | `tailtag.db.connection.attempts` outcomes and `tailtag.db.connection.duration` p95 | [dependency health](backend-dependency-health.md#postgresql) |
| `worker_timeouts` | `WORKER TIMEOUT` or `SIGKILL` lines from `gunicorn.error`: `render logs` for Render Staging | [runtime failures](backend-service-signals.md#runtime-failures) |
| `restarts_or_oom` | Restarts, redeploys and out-of-memory kills: the Render service Events page | [dependency health](backend-dependency-health.md#runtime-resources) |
| `runtime_resources` | API service CPU and memory for the window: the Render service Metrics page | [dependency health](backend-dependency-health.md#runtime-resources) |
| `domain_outcomes` | #213 outcome counts, such as `tailtag.catches.confirmation` rejected by `tailtag.reason` | [domain outcomes](backend-domain-outcomes.md) |

Use `observed_pressure` only for evidence of saturation or failure inside the
window, `observed_normal` when the signal was checked and looked ordinary, and
`not_observed` when it was not checked or not available. The file contains no
free text, links or screenshots. Keep any screenshots in the private archive,
separate from the file. The context helps readers tell an application or domain
failure apart from database or runtime pressure. It never changes the verdict.
Sentry traces are sampled, so the simulator's own latency remains the primary
measurement.

Promote a reviewed run with `task sim-baseline-promote`, as described in the
simulator README. Promotion takes effect only through a reviewed pull request.
Never promote from the host.

## External acceptance record

Keep preparation/offline evidence separate from live evidence. An authorized live milestone needs:

- Provider evidence that this exact host matches the [approved host](#host-selection-and-private-inventory), plus installed OS/runtime/package versions and SSH/firewall/swap/core/logging checks.
- The verified immutable image ID, `linux/amd64`, simulator SHA, lock/archive hashes, prepared UUID/configuration/safety, and actual pinned backend source SHA/deployment/environment.
- Public DNS resolution, TLS certificate/hostname verification and actual public peer address evidence from the host. Correlate bounded observation with the run; a maintainer-side probe alone cannot prove container traffic used public ingress. Record provider/region/backend identity without publishing private account or billing identifiers.
- The five-minute/20-identity run's versioned report and companion with CPU, memory, CPU steal, realized concurrency and scheduling-lag evidence, plus backend observations or explicit unavailable status.
- A separate small manual-interrupt run, nonzero/interrupted report, bounded finalization and acknowledged fixture/session/lease recovery; no resumption or overlapping workload.
- Trusted terminal receipts or documented exact-run manual recovery, pool/retained checks, any holds/uncertainty, and hash-verified SSH retrieval into the maintainer's milestone archive.

Current checkpoint (2026-10-10 UTC): the [native Staging proof](../specs/2026-10-10-external-simulation-host-staging-proof.md) records the passed twenty-identity five-minute normal run, a separate intentional interrupt, public connections observed in that stop container, and acknowledged exact-run recovery. All twenty identities are available, with no leases, quarantine, retained/unfinished fixtures, host holds or task containers remaining. Original failed/interrupted evidence is preserved. Plan class, included transfer, usage/overage and project/billing ownership still require private provider confirmation before issue closeout; no new live workload is needed for these completed milestones.
