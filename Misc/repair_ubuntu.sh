#!/bin/bash
# Ubuntu/Debian package maintenance and online integrity diagnostics.
set -euo pipefail

DRY_RUN=0
LOG_FILE=
LOG_OPEN=0
WORK=
LOG_STAGE=
FAILED=0
FINDINGS=0
PACKAGE_KNOWN=1
REPAIR_NEEDED=0
DPKG_INTERRUPTED=0
REPAIR_VERIFIED=0

log() {
    local line
    printf -v line '[%(%F %T)T] [%s] %s' -1 "$1" "$2"
    printf '%s\n' "$line"
    if (( LOG_OPEN )); then printf '%s\n' "$line" >&3; fi
}

fail() { FAILED=1; log ERROR "$1"; }
finding() { FINDINGS=1; log WARNING "$1"; }

usage() {
    printf 'Usage: %s [-d|--dry-run] [-l|--log NEW_FILE] [-h|--help]\n' "$0"
    printf '%s\n' 'Dry-run performs read-only checks, without installing tools or writing a default log.' \
        'Live runs require root. By default a private log is created in /var/log.' \
        'Exit 0: completed without unresolved findings; 1: failure, incomplete check, or unresolved finding.'
}

parse_args() {
    while (( $# )); do
        case $1 in
            -d|--dry-run) DRY_RUN=1 ;;
            -h|--help) usage; exit 0 ;;
            -l|--log)
                if [[ -z ${2:-} || $2 == -* ]]; then log ERROR '--log requires a filename'; exit 1; fi
                LOG_FILE=$2
                shift ;;
            *) log ERROR "Unknown option: $1"; usage; exit 1 ;;
        esac
        shift
    done
}

check_root() {
    if (( ! DRY_RUN && EUID != 0 )); then log ERROR 'Live repairs require root.'; exit 1; fi
}

trusted_root_dir() {
    local rest=$1 create=$2 path=/ part metadata mode
    [[ $rest == /* ]] || rest="$(pwd -P)/$rest"
    # Walk from the trusted root, never through an unchecked ancestor. In a
    # root-owned sticky directory another user cannot rename our owned entry.
    while [[ -n $rest ]]; do
        part=${rest%%/*}
        if [[ $rest == */* ]]; then rest=${rest#*/}; else rest=; fi
        case $part in
            ''|.) continue ;;
            ..) path=${path%/*}; path=${path:-/}; continue ;;
        esac
        path=${path%/}/$part
        if [[ -L $path ]]; then log ERROR "Symlink in privileged directory path: $path"; return 1; fi
        if [[ ! -d $path && $create == yes ]]; then (umask 077; mkdir -- "$path") || return 1; fi
        metadata=$(stat -c '%u:%a' -- "$path") || return 1
        mode=${metadata#*:}
        if [[ ! -d $path || ${metadata%%:*} != 0 ]] || (( (8#$mode & 0022) && !(8#$mode & 01000) )); then
            log ERROR "Untrusted privileged directory: $path"; return 1
        fi
    done
}

init_log() {
    if [[ -n $LOG_FILE ]]; then
        local dir
        dir=$(dirname -- "$LOG_FILE")
        if (( EUID == 0 )); then
            trusted_root_dir "$dir" yes || exit 1
        else
            (umask 077; mkdir -p -- "$dir")
        fi
        # Publish an already-open private inode without following or replacing
        # anything at the requested path. Stage on the log's own filesystem.
        LOG_STAGE=$(mktemp -d -- "$dir/.repair-log.XXXXXXXX")
        (umask 077; : >"$LOG_STAGE/log")
        exec 3>>"$LOG_STAGE/log"
        if ! ln -T -- "$LOG_STAGE/log" "$LOG_FILE"; then log ERROR "Cannot create new log: $LOG_FILE"; exit 1; fi
        rm -- "$LOG_STAGE/log"
        rmdir -- "$LOG_STAGE"
        LOG_STAGE=
    elif (( ! DRY_RUN )); then
        LOG_FILE=$(mktemp /var/log/system_integrity_check.XXXXXXXX.log)
        exec 3>>"$LOG_FILE"
    else
        return 0
    fi
    LOG_OPEN=1
    log INFO "Log: $LOG_FILE"
}

cleanup() {
    local rc=$?
    trap - EXIT
    if [[ -n $LOG_STAGE ]]; then
        rm -f -- "$LOG_STAGE/log" || rc=1
        rmdir -- "$LOG_STAGE" || rc=1
    fi
    if [[ -n $WORK ]]; then
        rm -f -- "$WORK/out" "$WORK/err" || rc=1
        rmdir -- "$WORK" || rc=1
    fi
    exit "$rc"
}

details() {
    local line
    while IFS= read -r line || [[ -n $line ]]; do log DETAIL "$line"; done < "$1"
}

capture() { "$@" </dev/null >"$WORK/out" 2>"$WORK/err"; }

perform() {
    local label=$1 rc
    shift
    if (( DRY_RUN )); then log INFO "Would run: $*"; return 0; fi
    log INFO "$label: $*"
    if capture "$@"; then
        details "$WORK/err"
        log INFO "Completed: $label"
    else
        rc=$?
        fail "$label failed (exit $rc)"
        details "$WORK/out"; details "$WORK/err"
        return 1
    fi
}

check_packages() {
    local args=() rc
    REPAIR_NEEDED=0
    DPKG_INTERRUPTED=0
    PACKAGE_KNOWN=1
    if (( DRY_RUN )); then
        # apt-get check normally builds package caches; don't lock or persist them.
        args=(-s -o Dir::Cache::pkgcache= -o Dir::Cache::srcpkgcache=)
    fi
    if capture apt-get "${args[@]}" check; then
        log INFO 'Package dependency check passed'
    else
        rc=$?
        details "$WORK/out"; details "$WORK/err"
        if grep -Eq "^E: dpkg was interrupted, you must manually run '(sudo )?dpkg --configure -a' to correct the problem\\." "$WORK/err"; then
            DPKG_INTERRUPTED=1; REPAIR_NEEDED=1
            log WARNING 'Interrupted dpkg transaction requires pending configuration'
        elif grep -Eq '^E: Unmet dependencies|^The following packages have unmet dependencies:' "$WORK/out" "$WORK/err"; then
            REPAIR_NEEDED=1
            log WARNING 'Unmet package dependencies detected'
        else
            PACKAGE_KNOWN=0
            fail "Cannot diagnose package dependencies (apt-get check exit $rc)"
        fi
    fi
    if capture dpkg --audit; then
        details "$WORK/err"
        if [[ -s $WORK/out ]]; then
            details "$WORK/out"; REPAIR_NEEDED=1; log WARNING 'dpkg reported inconsistent package state'
        fi
    else
        PACKAGE_KNOWN=0; fail 'dpkg audit failed'; details "$WORK/err"
    fi
}

check_integrity() {
    local rc
    if ! command -v debsums >/dev/null; then
        if (( DRY_RUN )); then
            fail 'Checksum check unavailable: would install debsums in live mode'
            return 0
        fi
        if (( ! PACKAGE_KNOWN || REPAIR_NEEDED )); then
            fail 'Checksum check unavailable: package state does not permit installing debsums'
            return 0
        fi
        if ! perform 'Install debsums' apt-get -y install debsums; then
            PACKAGE_KNOWN=0
            log WARNING 'Package state unknown after failed install; skipping package cleanup'
            return 0
        fi
    fi
    if capture timeout 300 debsums -c; then
        log INFO 'Checksums passed for files covered by debsums'
    else
        rc=$?
        case $rc in
            2|3) finding 'debsums detected changed or missing package files' ;;
            124) fail 'Package checksum check timed out' ;;
            *) fail "Package checksum check failed (exit $rc)" ;;
        esac
        details "$WORK/out"
    fi
    details "$WORK/err"
}

repair_packages() {
    if (( ! PACKAGE_KNOWN || ! REPAIR_NEEDED )); then return 0; fi
    local ok=1
    if (( DPKG_INTERRUPTED )); then
        # capture closes stdin; force noninteractive conffile defaults per dpkg(1).
        if ! perform 'Recover interrupted dpkg' dpkg --force-confdef --force-confold --configure -a; then PACKAGE_KNOWN=0; return 0; fi
        if (( DRY_RUN )); then log INFO 'Would recheck package state after pending configuration'; return 0; fi
        check_packages
        if (( ! PACKAGE_KNOWN || DPKG_INTERRUPTED )); then
            PACKAGE_KNOWN=0; fail 'Could not verify recovery of interrupted dpkg'; return 0
        fi
    fi
    if (( REPAIR_NEEDED )); then
        perform 'Fix dependencies' apt-get -y --fix-broken install || ok=0
        perform 'Configure pending packages' dpkg --force-confdef --force-confold --configure -a || ok=0
        if (( ! DRY_RUN )); then check_packages; fi
    fi
    if (( DRY_RUN )); then return 0; fi
    if (( ok && PACKAGE_KNOWN && ! REPAIR_NEEDED )); then
        REPAIR_VERIFIED=1; log INFO 'Package repair verified'
    else
        fail 'Package repair did not complete successfully; skipping package cleanup'
        PACKAGE_KNOWN=0
    fi
}

check_kernel_disk() {
    local pattern='filesystem error|ext[234]-fs error|corruption|journal error|journal abort|I/O error|oops|kernel panic|segfault|general protection fault'
    if capture dmesg; then
        if grep -iE "$pattern" "$WORK/out" >/dev/null; then finding 'Kernel messages contain filesystem or kernel errors'; fi
    else
        fail 'Could not read kernel messages'; details "$WORK/err"
    fi
    local usage
    if capture df -P / && usage=$(awk 'NR==2 {print $5}' "$WORK/out") && [[ $usage =~ ^([0-9]+)%$ ]]; then
        if (( 10#${BASH_REMATCH[1]} > 95 )); then finding "Root filesystem is $usage full"; else log INFO "Root filesystem usage: $usage"; fi
    else
        fail 'Could not determine root filesystem usage'; details "$WORK/err"
    fi
    log INFO 'Online checks do not replace an offline filesystem check.'
}

check_journal() {
    local count
    # Stream journal messages instead of retaining a week of logs on disk.
    if count=$(journalctl --system --since='7 days ago' --no-pager -o cat 2>"$WORK/err" |
        awk 'tolower($0) ~ /filesystem.*error|ext[234].*error/ {n++} END {print n+0}'); then
        if (( count )); then finding "Filesystem errors in recent journal: $count"; fi
    else
        fail 'Could not query filesystem journal entries'
    fi
    journal_diagnostics
    if capture journalctl --system --since='24 hours ago' -p crit --no-pager; then
        if grep -Ev '^(-- No entries --)?$' "$WORK/out" >/dev/null; then finding 'Recent critical journal entries detected'; fi
    else
        fail 'Could not query critical journal entries'
    fi
    journal_diagnostics
}

journal_diagnostics() {
    # journalctl can return zero with a partial view. Its unquiet stderr
    # reports access hints and ignored/unreadable journal files separately.
    if [[ -s $WORK/err ]]; then
        fail 'System journal coverage could not be verified'; details "$WORK/err"
    fi
}

check_services_logs() {
    if command -v journalctl >/dev/null; then check_journal; else log INFO 'journalctl unavailable; journal checks skipped'; fi
    if ! command -v systemctl >/dev/null; then log INFO 'systemctl unavailable; service checks skipped'; return 0; fi
    if capture systemctl --failed --no-legend --no-pager; then
        if [[ -s $WORK/out ]]; then finding 'Failed system units detected'; details "$WORK/out"; fi
    else
        fail 'Could not query failed units'; details "$WORK/err"
    fi
}

system_summary() {
    local value
    log INFO 'SYSTEM INTEGRITY SUMMARY'
    if command -v lsb_release >/dev/null && value=$(lsb_release -ds 2>/dev/null); then log INFO "OS: $value"; fi
    if command -v uname >/dev/null && value=$(uname -r); then log INFO "Kernel: $value"; fi
    if command -v uptime >/dev/null && value=$(uptime -p 2>/dev/null); then log INFO "Uptime: $value"; fi
    if (( LOG_OPEN )); then log INFO "Full log: $LOG_FILE"; fi
}

main() {
    parse_args "$@"
    check_root
    export LC_ALL=C DEBIAN_FRONTEND=noninteractive
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    init_log
    if (( EUID == 0 )); then trusted_root_dir "${TMPDIR:-/tmp}" no || exit 1; fi
    WORK=$(mktemp -d -- "${TMPDIR:-/tmp}/repair_ubuntu.XXXXXXXX")
    if (( DRY_RUN )); then log INFO 'DRY-RUN: no package, bootloader or system configuration changes'; fi
    local cmd
    for cmd in apt-get dpkg timeout dmesg df awk grep; do
        if ! command -v "$cmd" >/dev/null; then fail "Required command missing: $cmd"; return 1; fi
    done
    perform 'Refresh package database' apt-get -o APT::Update::Error-Mode=any update || :
    check_packages
    repair_packages
    check_integrity
    check_kernel_disk
    check_services_logs
    if (( PACKAGE_KNOWN && ! REPAIR_NEEDED )); then
        perform 'Remove orphaned packages' apt-get -y autoremove || :
        perform 'Clean package cache' apt-get autoclean || :
    fi
    if command -v update-grub >/dev/null; then perform 'Update GRUB' update-grub || :; else log INFO 'update-grub unavailable; skipping'; fi
    system_summary
    if (( REPAIR_VERIFIED )); then log INFO 'Package repairs were verified; consider rebooting when convenient.'; fi
    if (( FAILED || FINDINGS || REPAIR_NEEDED )); then
        log WARNING 'Completed with unresolved findings or incomplete operations'
        return 1
    fi
    log INFO 'Completed all applicable checks without unresolved findings'
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
