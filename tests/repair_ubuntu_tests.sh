#!/bin/bash
# No real package, bootloader, kernel, service or journal commands are on the
# child's PATH. Run the harness itself with bash on Linux (no sudo required).
set -euo pipefail
script=$(cd -- "$(dirname -- "$0")/.." && pwd)/Misc/repair_ubuntu.sh
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
bin=$root/bin
tmp=$root/tmp
mkdir -- "$bin" "$tmp"
for cmd in awk grep mktemp rm rmdir mkdir dirname ln stat timeout; do
    ln -s -- "$(command -v "$cmd")" "$bin/$cmd"
done
cat >"$root/stub" <<'STUB'
#!/bin/bash
set -eu
cmd=${0##*/}
printf '%s %s\n' "$cmd" "$*" >>"$TRACE"
# Every diagnostic and repair command must run with a single private workspace
# created by this invocation, including commands executed before a failure.
workdirs=("$TMPDIR"/repair_ubuntu.*)
if (( ${#workdirs[@]} != 1 )) || [[ ! -O ${workdirs[0]} || $(stat -c %a "${workdirs[0]}") != 700 ]]; then
    printf 'UNSAFE_WORKSPACE\n' >>"$TRACE"
    printf 'Temporary workspace is absent, unowned, or not private\n' >&2
    exit 97
fi
case "$cmd" in
    apt-get)
        case " ${*} " in
            *' check '*)
                case "$SCENE" in
                    apt-error) echo 'E: Unable to open lock' >&2; exit 100 ;;
                    interrupted*)
                        if [[ ! -f $STATE || $SCENE == interrupted-still ]]; then
                            echo "E: dpkg was interrupted, you must manually run 'sudo dpkg --configure -a' to correct the problem." >&2
                            exit 100
                        fi
                        if [[ $SCENE == interrupted-deps && $(<"$STATE") != fixed ]]; then
                            echo 'E: Unmet dependencies.' >&2; exit 100
                        fi ;;
                    broken|residual|fix-fails|configure-fails)
                        if [[ ! -f $STATE || $SCENE == residual ]]; then
                            echo 'E: Unmet dependencies. Try apt --fix-broken install.' >&2; exit 100
                        fi ;;
                esac ;;
            *' update '*) [[ $SCENE != update-fails ]] ;;
            *' --fix-broken '*) echo fixed >"$STATE"; [[ $SCENE != fix-fails ]] ;;
            *' autoremove '*) [[ $SCENE != autoremove-fails ]] ;;
            *' autoclean '*) [[ $SCENE != autoclean-fails ]] ;;
            *' debsums '*) [[ $SCENE != install-fails ]] && ln -s "$0" "$PATH/debsums" ;;
            *) exit 99 ;;
        esac ;;
    dpkg)
        case $* in
            --audit)
                if [[ $SCENE == dpkg-audit && ! -f $STATE ]]; then echo 'Package needs configuring'; fi
                [[ $SCENE != dpkg-error ]] ;;
            '--force-confdef --force-confold --configure -a') : >>"${STATE:?}"; [[ $SCENE != configure-fails && $SCENE != interrupted-fails ]] ;;
            *) exit 99 ;;
        esac ;;
    debsums)
        case "$SCENE" in
            mismatch) echo '/usr/lib/changed'; exit 2 ;;
            timeout) exit 124 ;;
            bad-checksum-command) exit 255 ;;
        esac ;;
    df)
        echo 'Filesystem 1024-blocks Used Available Capacity Mounted on'
        case "$SCENE" in
            bad-df) echo 'unparseable' ;;
            full) echo '/dev/root 100 99 1 99% /' ;;
            *) echo '/dev/root 100 20 80 20% /' ;;
        esac ;;
    journalctl)
        [[ " $* " == *' --system '* ]] || exit 99
        if [[ $SCENE == journal-error ]]; then echo 'No access' >&2; exit 1; fi
        if [[ $SCENE == partial-* && " $* " != *' -q '* ]]; then
            if [[ $SCENE == partial-week && $* == *'7 days'* || $SCENE == partial-day && $* == *'24 hours'* ]]; then
                echo 'Hint: You are currently not seeing messages from other users and the system.' >&2
            fi
        fi
        if [[ $SCENE == empty-journal ]]; then echo '-- No entries --'; fi
        if [[ $SCENE == filesystem && $* == *'7 days'* ]]; then echo 'EXT4-fs error'; fi
        if [[ $SCENE == critical && $* == *'24 hours'* ]]; then echo 'critical entry'; fi ;;
    dmesg)
        case "$SCENE" in
            kernel) echo 'kernel panic' ;;
            kernel-error) echo 'Permission denied' >&2; exit 1 ;;
            signal) kill -TERM "$PPID" ;;
        esac ;;
    systemctl)
        if [[ $SCENE == unit ]]; then echo 'x.service loaded failed failed'; fi
        [[ $SCENE != service-error ]] ;;
    update-grub) [[ $SCENE != grub-fails ]] ;;
    *) exit 99 ;;
esac
STUB
chmod +x "$root/stub"
cd -- "$root"
cat >"$root/live-harness.sh" <<'HARNESS'
source "$1"
shift
check_root() { :; }
main "$@"
HARNESS
for cmd in apt-get dpkg debsums df journalctl dmesg systemctl update-grub; do
    ln -s -- "$root/stub" "$bin/$cmd"
done

die() { printf 'FAIL: %s (%s)\n' "$1" "$scene" >&2; cat "$out" >&2; exit 1; }
has() { grep -Fq -- "$1" "$2" || die "Expected '$1' in $2"; }
lacks() { if grep -Fq -- "$1" "$2"; then die "Unexpected '$1' in $2"; fi; }
out=$root/output
trace=$root/trace
state=$root/state
logfile=$root/'new log'
cases=0
bounded_run() {
    local deadline=$1
    shift
    timeout --kill-after=1s "$deadline" "$@"
}

run_case() {
    local expected=$1 mode=$2 rc=0
    scene=$3
    shift 3
    local -a entry=("$script")
    if [[ $mode == live ]]; then
        # Replace just the root check; execute the same main, traps, options and
        # subprocesses as the CLI. Never use a default live log outside the sandbox.
        entry=("$root/live-harness.sh" "$script" --log "$logfile")
    fi
    rm -f -- "$state" "$logfile"
    : >"$trace"
    bounded_run 10s env -i PATH="$bin" TMPDIR="$tmp" TRACE="$trace" STATE="$state" SCENE="$scene" \
        /bin/bash "${entry[@]}" "$@" >"$out" 2>&1 || rc=$?
    [[ $rc == "$expected" ]] || die "Expected status $expected, got $rc"
    if compgen -G "$tmp/*" >/dev/null || compgen -G "$root/.repair-log.*" >/dev/null; then die 'Leaked temporary files'; fi
    if [[ $expected == 1 ]]; then lacks 'Completed all applicable checks' "$out"; fi
    lacks UNSAFE_WORKSPACE "$trace"
    cases=$((cases + 1))
}

scene=deadline
rc=0
bounded_run 0.5s /bin/bash -c 'trap "" TERM; exec sleep 8' >"$out" 2>&1 || rc=$?
[[ $rc == 137 ]] || die "Deadline did not escalate to KILL: $rc"

# Exercise the exact source guard and directory validator without elevation.
# The fixture has no system binaries on PATH, even if a future footer changes.
scene=source-and-trust
mkdir -- "$root/hostile"
chmod 777 "$root/hostile"
cat >"$root/guard-test" <<'GUARD'
script=$1; root=$2
set -- --dry-run --log "$root/must-not-create"
source "$script"
[[ ! -e $root/must-not-create && ! -s $TRACE ]]
trusted_root_dir /tmp no
if trusted_root_dir "$root/hostile/new" yes; then exit 1; fi
[[ ! -e $root/hostile/new ]]
echo 'Source and trust checks passed'
GUARD
: >"$trace"
bounded_run 5s env -i PATH="$bin" TMPDIR="$tmp" TRACE="$trace" STATE="$state" SCENE="$scene" \
    /bin/bash "$root/guard-test" "$script" "$root" >"$out" 2>&1 || die 'Source guard or directory trust check failed'
has 'Source and trust checks passed' "$out"

run_case 0 cli help --help
[[ ! -s $trace ]] || die 'Help ran system commands'
run_case 1 cli bad-args --log --dry-run
has '--log requires a filename' "$out"
[[ ! -e ./--dry-run && ! -s $trace ]] || die 'Malformed options caused side effects'
if (( EUID != 0 )); then
    run_case 1 cli nonroot --log "$logfile"
    [[ ! -e $logfile && ! -s $trace ]] || die 'Live CLI proceeded without root'
else
    run_case 1 cli root-untrusted -d --log "$root/hostile/new/log"
    [[ ! -e $root/hostile/new && ! -s $trace ]] || die 'Privileged CLI used hostile log directory'
    mkdir -- "$root/owned" "$root/target"
    chown 65534 "$root/owned"
    run_case 1 cli root-foreign-owner -d --log "$root/owned/new/log"
    [[ ! -e $root/owned/new && ! -s $trace ]] || die 'Privileged CLI accepted foreign owner'
    ln -s -- "$root/target" "$root/alias"
    run_case 1 cli root-symlink-parent -d --log "$root/alias/new/log"
    [[ ! -e $root/target/new && ! -s $trace ]] || die 'Privileged CLI followed a parent symlink'
fi
run_case 0 cli clean --dry-run
has 'apt-get -s -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache= check' "$trace"
has 'debsums -c' "$trace"
lacks 'Log:' "$out"
run_case 1 cli broken --dry-run
has 'Would run: apt-get -y --fix-broken install' "$out"
for command in ' update' ' --configure' ' install' ' autoremove' ' autoclean' 'update-grub'; do lacks "$command" "$trace"; done

run_case 0 live clean
has 'Completed all applicable checks' "$logfile"
[[ $(stat -c %a "$logfile") == 600 ]] || die 'Unexpected log permissions'
lacks '--configure' "$trace"
has 'apt-get -y autoremove' "$trace"
for scene in broken dpkg-audit; do
    run_case 0 live "$scene"
    has 'Package repair verified' "$logfile"
    [[ $(grep -c -- '--audit' "$trace") == 2 ]] || die 'Missing audit recheck'
done
run_case 0 live interrupted-clean
has 'Package repair verified' "$logfile"; lacks '--fix-broken' "$trace"
run_case 0 live interrupted-deps
[[ $(grep -E '^(apt-get check|dpkg --force-confdef --force-confold --configure|apt-get -y --fix-broken)' "$trace") == \
    $'apt-get check\ndpkg --force-confdef --force-confold --configure -a\napt-get check\napt-get -y --fix-broken install\ndpkg --force-confdef --force-confold --configure -a\napt-get check' ]] || die 'Incorrect recovery order'
for scene in interrupted-still interrupted-fails; do
    run_case 1 live "$scene"
    lacks '--fix-broken' "$trace"; lacks autoremove "$trace"
done
run_case 1 cli interrupted-clean -d
has 'Would recheck package state' "$out"; lacks 'dpkg --configure' "$trace"
for scene in fix-fails configure-fails residual; do
    run_case 1 live "$scene"
    lacks 'Package repair verified' "$out"
    lacks 'autoremove' "$trace"
done
for scene in apt-error dpkg-error; do
    run_case 1 live "$scene"
    lacks '--fix-broken' "$trace"; lacks 'autoremove' "$trace"
done
for scene in update-fails autoremove-fails autoclean-fails grub-fails; do
    run_case 1 live "$scene"
    has 'failed (exit' "$logfile"
done
for scene in mismatch timeout bad-checksum-command kernel kernel-error filesystem critical \
    journal-error unit service-error bad-df full; do
    run_case 1 cli "$scene" -d
    has 'unresolved findings or incomplete operations' "$out"
done
run_case 0 cli empty-journal -d
for scene in partial-week partial-day; do
    run_case 1 cli "$scene" -d
    has 'System journal coverage could not be verified' "$out"
done
run_case 143 cli signal -d
rm -- "$bin/debsums"
run_case 1 cli missing-debsums -d
has 'would install debsums' "$out"; lacks 'install debsums' "$trace"
run_case 1 live install-fails
has 'Install debsums failed' "$logfile"
lacks autoremove "$trace"; lacks autoclean "$trace"
run_case 0 live install-succeeds
has 'debsums -c' "$trace"; has autoremove "$trace"; has autoclean "$trace"
ln -s -- "$root/does-not-exist" "$root/symlink"
run_case 1 cli link --dry-run --log "$root/symlink"
[[ ! -e $root/does-not-exist && ! -s $trace ]] || die 'Followed log symlink'
printf 'original\n' >"$root/existing"
run_case 1 cli collision -d --log "$root/existing"
[[ $(<"$root/existing") == original && ! -s $trace ]] || die 'Overwrote previous log'
printf 'PASS: %d isolated repair scenarios\n' "$cases"
