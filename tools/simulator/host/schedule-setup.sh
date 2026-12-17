#!/usr/bin/env bash
# Install the scheduled layout of the simulation host, and one release (#336, ADR 0015).
#
# Run it as root, from the workspace archive that you verified. The host runbook has
# the steps (docs/operations/simulation-host.md). WORK is a root-owned directory with
# simulator.tar, release.json and workspace.tar.gz. Run it again for each new release.
# It holds no secret, and it never enables the nightly timer.
set -euo pipefail
umask 022

login=tailtag_sim        # SSH login of the operator
run=tailtag_run          # runs the units
load=tailtag_load        # runs the workload container
evidence=tailtag_evidence  # group that reads the published evidence
code=/srv/tailtag-simulator
state=/var/lib/tailtag-simulator
attended=/srv/tailtag-simulator.attended
units=(tailtag-sim@nightly.service tailtag-sim@smoke.service)

fail() { echo "FAIL schedule-setup: $1" >&2; exit 1; }

[[ $EUID == 0 ]] || fail "run it as root"
[[ $# == 1 && $1 == /* && -d $1 && ! -L $1 ]] || fail "usage: schedule-setup.sh WORK"
work=$1
[[ $(stat -c %u:%a "$work") == 0:700 ]] || fail "WORK must be private to root"
for name in simulator.tar release.json workspace.tar.gz; do
  [[ -f $work/$name && ! -L $work/$name ]] || fail "$name is missing"
done
source_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd -P)
[[ $source_root == "$work"/* ]] || fail "run the copy from the workspace archive"
sha=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["simulator_sha"])' "$work/release.json")
[[ $sha =~ ^[0-9a-f]{40}$ ]] || fail "release.json is not valid"
id "$login" >/dev/null || fail "$login does not exist: run bootstrap.sh first"
[[ " $(id -nG "$login") " != *" sudo "* ]] || fail "$login must not have sudo"

# 1. Nothing can be active, and no run can wait for recovery.
active=$(systemctl is-active tailtag-sim-nightly.timer || true)
# A refusal here changes nothing.
trap 'if [[ $active == active ]]; then systemctl start tailtag-sim-nightly.timer; fi' EXIT
systemctl stop tailtag-sim-nightly.timer 2>/dev/null || true
if [[ -f $state/schedule.lock ]]; then
  # The login can still start a smoke run. With this lock, it refuses to start.
  exec 9< "$state/schedule.lock"
  flock --nonblock 9 || fail "a run is active"
fi
for unit in "${units[@]}"; do
  case $(systemctl show --property=ActiveState --value "$unit") in
    inactive | failed) ;;
    *) fail "$unit is active" ;;
  esac
done
[[ -z $(docker ps --all --quiet --filter label=tailtag.run_id) ]] || fail "a run container exists"
for root in "$code" "$state"; do
  [[ ! -d $root/runs || -z $(find "$root/runs" -maxdepth 2 -name recovery-hold.json) ]] ||
    fail "a recovery hold exists in $root"
done
# From here, a failure leaves the timer stopped until this script passes.
trap - EXIT

# 2. Users. Only the service user reaches Docker, and nobody but the login has SSH.
dpkg --status polkitd >/dev/null 2>&1 || apt-get install -y polkitd
getent group "$evidence" >/dev/null || groupadd --system "$evidence"
id "$load" >/dev/null 2>&1 || useradd --system --user-group --no-create-home \
  --home-dir /nonexistent --shell /usr/sbin/nologin "$load"
id "$run" >/dev/null 2>&1 || useradd --system --user-group --no-create-home \
  --home-dir "$state/home" --shell /usr/sbin/nologin "$run"
usermod --append --groups "docker,$load,$evidence" "$run"
usermod --append --groups "$evidence" "$login"
printf 'DenyUsers %s %s\n' "$run" "$load" > /etc/ssh/sshd_config.d/80-tailtag-schedule.conf
install -d -m 0755 /run/sshd  # Absent until the first SSH session after a reboot.
sshd -t
systemctl try-reload-or-restart ssh
if [[ " $(id -nG "$login") " == *" docker "* ]]; then
  gpasswd --delete "$login" docker >/dev/null
fi
# A session that is already open keeps the docker group until it ends.
pkill -KILL -u "$login" || true

# 3. The attended layout moves aside and stays complete. Run state is copied from it.
if [[ -d $code && $(stat -c %U "$code") == "$login" ]]; then
  [[ ! -e $attended ]] || fail "$attended exists"
  mv -- "$code" "$attended"
  chown root:root "$attended"
fi
install -d -m 0755 "$code" "$code/releases" "$code/operator" "$code/tools" "$code/tools/bin"
install -d -m 0700 -o "$login" -g "$login" "$code/incoming"
install -d -m 0750 -o "$run" -g "$evidence" "$code/runs" "$code/operator-state"
install -d -m 0700 -o "$run" -g "$run" "$state" "$state/home" "$state/home/.config" \
  "$state/home/.config/tailtag"
for name in runs operator-state; do
  [[ ! -e $state/$name ]] || continue
  rm -rf -- "$state/.$name"
  if [[ -d $attended/$name && ! -L $attended/$name ]]; then
    cp --archive -- "$attended/$name" "$state/.$name"
  else
    install -d -m 0700 "$state/.$name"
  fi
  chown --recursive --no-dereference "$run:$run" "$state/.$name"
  mv -- "$state/.$name" "$state/$name"
done
targets=.config/tailtag/staging-clean-rebuild-targets.json
if [[ ! -e $state/home/$targets ]]; then
  # Read as the login, so a link in its home cannot make root read another file.
  login_home=$(getent passwd "$login" | cut -d: -f6)
  runuser -u "$login" -- cat "$login_home/$targets" > "$work/targets.json" ||
    fail "$login has no selector manifest"
  install -m 0600 -o "$run" -g "$run" "$work/targets.json" "$state/home/$targets"
fi

# 4. Tools. Root owns them, also the Python that uv downloads.
fetch() { # URL SHA256 FILE
  curl --fail --silent --show-error --location --retry 3 "$1" -o "$3"
  printf '%s  %s\n' "$2" "$3" | sha256sum --check --status || fail "$(basename "$3") has another hash"
}
# The same pins as bootstrap.sh and .github/actions/install-go-task/action.yml.
fetch https://github.com/astral-sh/uv/releases/download/0.9.17/uv-x86_64-unknown-linux-gnu.tar.gz \
  0114d54f9aafd07516cf1cadfe72afa970f5fd293fbe82dd924b8a7b42c984d8 "$work/uv.tar.gz"
fetch https://github.com/go-task/task/releases/download/v3.54.0/task_linux_amd64.tar.gz \
  680859dbb4d881a9c72d4d9a8f510825450849af8567deacd7302c01124416fb "$work/task.tar.gz"
tar --extract --gzip --no-same-owner --file "$work/uv.tar.gz" --directory "$work"
tar --extract --gzip --no-same-owner --file "$work/task.tar.gz" --directory "$work" task
install -m 0755 "$work/uv-x86_64-unknown-linux-gnu/uv" "$code/tools/uv"
install -m 0755 "$work/task" "$code/tools/bin/task"

# 5. The release. The verified archive installs itself, so root runs no older code.
export UV_PYTHON_INSTALL_DIR=$code/tools/python UV_MANAGED_PYTHON=1
export UV_CACHE_DIR=$work/uv-cache UV_LINK_MODE=copy
readable=("$code" "$code/releases" "$code/operator" "$code/tools" "$code/tools/uv")
if [[ $(readlink "$code/current" || true) != "$code/releases/$sha" ]]; then
  rm -rf -- "$code/releases/$sha" "$code/operator/$sha"
  # The installer accepts only private directories.
  trap 'chmod 0755 "${readable[@]}"' EXIT
  chmod 0700 "${readable[@]}"
  installer() {
    "$code/tools/uv" run --directory "$source_root/tools/simulator" --locked --no-dev \
      --python 3.13.11 python -m tailtag_simulator.host_release "$@" --root "$code"
  }
  installer install-runtime --archive "$work/simulator.tar" --metadata "$work/release.json"
  installer install-operator --archive "$work/workspace.tar.gz" --source-sha "$sha" \
    --archive-sha256 "$(sha256sum "$work/workspace.tar.gz" | cut -d' ' -f1)"
  chmod -R a+rX,go-w "$code/releases/$sha" "$code/operator/$sha"
fi
chmod 0755 "${readable[@]}"
chmod -R a+rX,go-w "$code/tools"
# Nothing that the service runs can belong to another user or be open to a change.
[[ -z $(find "$code/tools" "$code/releases" "$code/operator" ! -type l \
  \( ! -user root -o -perm /022 \) -print -quit) ]] || fail "the code is not private to root"
[[ -z $(find "$code/tools" "$code/releases" "$code/operator" -type l ! -user root \
  -print -quit) ]] || fail "the code has a foreign link"
ln -sfn -- "$code/releases/$sha" "$code/current.new"
mv --no-target-directory -- "$code/current.new" "$code/current"
runuser -u "$run" -- env --chdir="$code/current" .venv/bin/python -c 'import tailtag_simulator.host_schedule' ||
  fail "$run cannot run the release"

# 6. Units and the rights of the login.
install -d -m 0700 /etc/credstore.encrypted
host=$source_root/tools/simulator/host/systemd
install -m 0644 "$host"/*.service "$host"/*.timer /etc/systemd/system/
install -m 0644 "$host/50-tailtag-simulator.rules" /etc/polkit-1/rules.d/
systemctl daemon-reload
systemctl enable --quiet tailtag-sim-control@boot.service
exec 9<&- # The sweep takes this lock.
systemctl start tailtag-sim-control@boot.service
# "Enabled" is the decision of the owner, also after a setup that failed.
timer=$(systemctl is-enabled tailtag-sim-nightly.timer || true)
if [[ $timer == enabled ]]; then systemctl start tailtag-sim-nightly.timer; fi
echo "PASS schedule-setup release=$sha timer=$timer"
