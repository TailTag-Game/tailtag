# Notification worker

This guide covers the background process that sends alerts for player events. [ADR 0017](../adrs/0017-send-push-notifications-through-firebase.md) records the decision. [#689](https://github.com/TailTag-Game/tailtag/issues/689) built the worker, and its refinement holds the full rules.

The worker has only a fake sender today. It decides about each alert, but no phone gets one. [#690](https://github.com/TailTag-Game/tailtag/issues/690) adds the Firebase sender. No environment has a worker yet. The owner creates the first one on Development when #690 is ready to start.

## Terms

- A player event is a stored record of something that happened to one player.
- An alert is a notification on a phone. One alert can cover many events.
- A waiting event is an event that has no decision from the worker yet.
- A claim is a saved mark that reserves an event for one alert.
- A sender is the code that gives one message to a push provider.
- The switch is the feature flag `notifications_enabled`.
- An installation ID identifies one copy of the app on one phone. It is private data.

## What the worker does

The command is `python manage.py run_notification_worker`. It accepts no network traffic. About once a second, it does these steps:

1. It locks its status row. If another worker holds the row, then this round claims nothing.
2. It skips each waiting event that is older than 1 hour, or older than the last change of the switch.
3. It finds the players who had no alert in the last 30 seconds and who have a waiting event.
4. For each player, it takes the kind with the oldest waiting event. It reads the settings, the phones, and the number at that moment.
5. It saves the claim, and then it gives the message to the sender.
6. It stores the result.

Every 10 seconds, it also creates an event for each catch session that has between 30 and 10 minutes left.

The worker never sends an alert twice. If it stops between a claim and its send, then that alert is lost. The request stays in the review list of the player.

| Sender result | What the worker does |
| --- | --- |
| Accepted | It stores `sent`. |
| Temporary fault | It tries again after at least 30 seconds, if no phone can have the alert. The wait grows to 5 minutes. |
| Phone gone | It deletes the phone, unless the phone registered again. |
| Refused, or an unknown result | It stores `failed`, and it never tries again. |

## Settings

The worker uses `config.settings.worker`. That module reads only these values:

| Variable | Value |
| --- | --- |
| `DJANGO_SETTINGS_MODULE` | `config.settings.worker` |
| `DATABASE_URL` | The internal address of the database of the same environment |
| `PGSSLMODE` | `require` |
| `DJANGO_SECRET_KEY` | A generated value. No other service needs the same one. |
| `SENTRY_DSN` | The same address as the API |
| `NOTIFICATION_SENDER` | Leave it out for the fake sender. Any other value stops the start until #690. |

Never give the worker a Clerk, Apple, or image storage value. Never give the API a sending credential. Permanent rule 2 of ADR 0017 allows only the worker to send.

## Create the worker on Development

The worker costs $7 each month on the `0.5c-512mb` plan. Each step is a separate authorized owner action.

1. Merge the pull request that adds the service `tailtag-notifications-dev` to `render.yaml`. It has the type `worker`, the region `oregon`, the same Dockerfile as the API, auto-deploy off, and the command `python manage.py run_notification_worker`.
2. In the Render dashboard, sync the Blueprint. At the prompt, enter `SENTRY_DSN`.
3. A Blueprint sync deploys the latest `main` commit to every service. Promote the intended Staging commit again. See [deploys outside the promotion](../development/staging.md#deploys-outside-the-promotion).
4. In the settings of the new service, look for its deploy hook. Store the URL as the secret `RENDER_DEVELOPMENT_WORKER_DEPLOY_HOOK_URL` of the `render-development` GitHub environment.
5. Give the service ID (`srv-…`) for the [pin](#pin-the-worker).
6. Make sure that the worker log shows "The notification worker started."
7. Open the operator console. Make sure that the "Notification worker" card shows a recent last run.

The Render documents do not say whether a background worker has a deploy hook. If step 4 finds none, then set auto-deploy to **On Commit** with the build filter `services/api/**`, as the cleanup cron job has. The worker then waits for the migrations by itself, and no alert goes out in that time.

## Deploy

The `Render Development deploy` workflow deploys the worker after the API. The step runs only after the API shows the commit and passes its smoke check, so the migrations are already applied. If the secret is not set, then the step writes a notice and changes nothing.

If the database does not have a migration of the image, then the worker waits and checks again every 5 seconds. Its log shows "The notification worker waits for the migrations."

During a deploy, the old and the new worker run together for about one minute. The status row lets only one of them claim at a time. Render then sends a stop signal to the old one. It claims nothing new, finishes the sends that it started, and exits. Render stops it by force after 30 seconds.

## Pin the worker

The worker is its own Render service. Without a pin, its logs and Sentry data show the environment `unknown`.

1. Compute the digest from the repository root:

   ```bash
   uv --directory services/api run --locked --no-sync python -c "from config.replacement_target_binding import fingerprint_render_worker as f; print(f('development', input('Worker service ID: ')))"
   ```

2. In a pull request, add the value to `_EXPECTED_RENDER_WORKER_DIGESTS` in `services/api/config/replacement_target_binding.py`.
3. After the deploy, make sure that a log line of the worker shows `"environment":"development"`.

A pin changes only the names in logs and Sentry. The guarded operator commands still refuse the worker.

## Turn alerts on or off

The switch is on the "Feature flags" page of the [operator console](operator-console.md#feature-flags). It starts in the off state.

- Off stops all alerts within 1 minute. A send that started can still finish.
- While it is off, the worker creates no session events. The API still stores all other events.
- Events from before the last change of the switch never cause an alert. Alerts that waited at the moment of a change are lost.
- The app reads the switch too. Do not turn it on in an environment with no worker, because the app then asks players for a permission that has no effect (#692).

## Status and signals

The "Notification worker" card on the console overview shows the switch, the last run, and the oldest event that can still cause an alert. A user with the permission `feature_flags.view_featureflag` sees it.

"Needs attention" lists the worker only while the switch is on:

| Message | What to do |
| --- | --- |
| No notification worker has run in this environment | Turn the switch off, or create the worker. |
| The notification worker has not run for more than 2 minutes | Read the Render log of the worker. Restart the service. If that does not help, turn the switch off. |
| An event has waited more than 5 minutes for its alert | The provider probably reports temporary faults. Make sure that the last run is recent, and read the worker log. |

No monitor sends an email for a stopped worker today (#689 W15).

Each alert records one `tailtag.notifications.alert` outcome. See [backend domain outcomes](backend-domain-outcomes.md#notification-alerts).

The worker log names only the type of an error. The text of an error can hold an installation ID, so never add it to a log line.

## Return to an older image

- An older API image works with the new fields. It stores events, deletes accounts, and runs the cleanup.
- No older worker image exists yet. Before a later migration changes a field that the worker reads, make sure that the worker still runs with it.

## Remove the worker

1. Turn the switch off.
2. Delete the service in the Render dashboard, and remove it from `render.yaml`.
3. Delete the GitHub secret `RENDER_DEVELOPMENT_WORKER_DEPLOY_HOOK_URL`. The deploy step then writes only a notice.

The events and the inbox of [#646](https://github.com/TailTag-Game/tailtag/issues/646) do not need the worker.

## Run it on your computer

With a local database and the local settings, run this command from `services/api`:

```bash
uv run python manage.py run_notification_worker
```

Press Ctrl+C to stop it. It uses the fake sender.
