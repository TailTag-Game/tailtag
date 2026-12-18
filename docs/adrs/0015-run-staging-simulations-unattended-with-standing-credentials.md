# Run Staging simulations unattended with standing credentials

**Status:** accepted (12-16-2026)

**Related issues:** [#336](https://github.com/TailTag-Game/tailtag/issues/336) (this decision and its [approved criteria](https://github.com/TailTag-Game/tailtag/issues/336#issuecomment-7789565792)), [#547](https://github.com/TailTag-Game/tailtag/issues/547) (the invited tester round)

This ADR replaces one rule of the [simulation host runbook](../operations/simulation-host.md): the host holds Render credentials only during an attended session. It chooses option A of the [scheduling design](../specs/2026-10-10-unattended-simulation-scheduling-design.md), changed for Render. [ADR 0011](0011-move-v0-hosting-from-railway-to-render.md) and [ADR 0012](0012-run-staging-and-production-in-render-virginia.md) stay in force.

## Context and constraints

The simulator tests Staging with synthetic players. The documented schedule has a nightly run and one Saturday run. Today, a person must start each run, so most nights have no run.

A run needs two credentials:

- an SSH key that Render accepts, for the relays. A relay is a script that runs one fixed operation on the Staging server.
- the Clerk Staging secret key, which signs in the synthetic players.

Facts that shape the decision:

- A Render SSH key belongs to a user account. Render does not limit a key to one service, command, or address ([Render SSH](https://render.com/docs/ssh)).
- A Render member with the Developer role has no shell in a protected environment. That member can still start a deploy there ([Render team members](https://render.com/docs/team-members)).
- Staging is protected today, and Development is not.
- The host login `tailtag_sim` is in the `docker` group. That group gives root power on the host.

## Decision

The host holds two standing credentials. A standing credential stays on the host when no person is present.

### Render account

- The SSH key belongs to a separate Render account that only the simulator uses. The account has the Developer role, and it is never an Admin. 2FA is not required.
- Protection is off for Staging and on for Development. The simulator account then has a shell on Staging only.
- Production must be in a workspace that does not contain the simulator account.
- The personal account of the owner has no key on the host.

### Clerk key

- The simulator has its own Clerk Staging key. The owner can revoke it and keep the key of the API.

### Users on the host

| User | Purpose | Limits |
| --- | --- | --- |
| `tailtag_sim` | SSH login of the operator | Not in the `docker` group. Cannot read a credential or change run state |
| `tailtag_run` | Runs the scheduled units | No SSH login. Cannot change the code that it runs |
| Container user | Runs the workload container | Reaches only the RPC socket, a read-only copy of the run manifest, and a report drop directory |

Root owns the units, the tools, the releases, and the workspaces.

### Credential handling

- systemd gives the credentials to the service from encrypted files. The SSH login cannot read them. The ping URL of Healthchecks.io, which reports each night, uses the same method.
- In unattended mode, the relay ignores every ssh config file and the ssh agent. It uses one explicit key path.
- An explicit flag makes the simulator read the Clerk key once from a pipe. The flag works only for a run that has a host manifest.
- No credential is in a process argument, an environment variable, a log, or a report.
- systemd 255 hides the credentials from the stop command of a unit. So the run itself sends the result of the night to Healthchecks.io. After a crash, Healthchecks.io alerts when the grace time ends.

### Limits on the schedule

- A schedule runs only while an arm file is present and not expired. The arm file expires after 30 days.
- The first failed run ends the night. No code clears a recovery hold after a failed run. A recovery hold is a file that blocks new runs until a person looks.
- The owner withdraws both credentials before the first #547 tester signs in. New credentials wait until the tester data is gone.
- The owner rotates both credentials at least every 90 days.

## Alternatives considered

| Option | Why not |
| --- | --- |
| The SSH key of the owner | It reaches every service that the owner can reach. |
| An unattended agent on the Mac of the owner | It runs only while the Mac is awake, online, and logged in. |
| A privileged API that exists only on Staging | It is the best long-term option. It needs new API behavior and its own security design. |
| A paused schedule during the tester round | The two credentials stay valid while real tester data is on Staging. |
| The SSH login also runs the tests | The `docker` group then lets a stolen login read both credentials. |
| A Sentry Cron monitor for the schedule | The free Sentry plan includes one, and the daily cleanup job uses it. A second one needs a paid plan. |

## Consequences and risks

The owner accepts these risks:

- A person who takes over the host while the credentials are there gets a shell on Staging and control of its Clerk users.
- Render cannot limit the SSH key to one service, command, or address.
- The Render account of the simulator can have no 2FA. The owner accepted this on 12-17-2026. A person with its password can do these things:
  - Read the Staging variables, open a shell on Staging, and change or deploy the Staging services.
  - See Development and start a deploy there.
  - Add an SSH key of their own. That key stays until a rotation removes every key and sets a new password.
- The Healthchecks.io account can have no 2FA. A person with its password can pause or delete the check, or change the alert email. That person can also read the ping URL and report false successes. A failed night then sends no alert. That person gets no access to Staging.
- Neither credential expires by itself.
- The owner can learn about a copied key days later, at the next review of the Render audit log.
- A restart of Staging in the last 3.5 minutes of a run is not detected.
- A failed night can leave synthetic data on Staging until a person recovers it.
- A person who steals the simulator login can change or delete Staging.

Other consequences:

- Each member with the Developer role now has a shell on Staging.
- A run that fails at night waits for a person. Later nights do not start until then.
- The security review requires the privileged API if simulations must run while real tester data is on Staging.

## Validation and rollback

This ADR does not enable a schedule. Before the owner arms the schedule, all these conditions must be true:

- The simulator key reaches Staging and fails on Development.
- A stuck container, a stopped unit, and a restart of the host leave no container and keep the hold.
- Removal of the Render member blocks the key.
- One supervised night passes through the real units, and a forced failure reaches the owner by email.
- An independent security review of the finished change has no open BLOCKER or HIGH finding.

Rollback: disarm the schedule, remove the Render member, revoke the Clerk key, and delete both credentials from the host. Then set the Render protection back. The [runbook](../operations/scheduled-simulations.md#go-back-to-attended-runs) tells how to restore the attended layout, which an attended session needs.
