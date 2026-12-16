#!/usr/bin/env bash
# Back up the WordPress database to Nextcloud.
#
# Dumps the database with WP-CLI, gzips it, uploads it to Nextcloud over
# WebDAV, then deletes backups there that are older than KEEP_DAYS.
#
# On the server this runs as root from a root-owned copy
# (/usr/local/sbin/apex-backup-db), started by apex-backup.timer. Only the dump
# runs as www-data. See README.md, "Database backups".
#
# Settings come from the environment (the systemd unit loads
# /etc/apex-backup.env):
#   NC_URL            Nextcloud base URL, e.g. https://ronyn.cx/nextcloud
#   NC_USER           Nextcloud login name
#   NC_APP_PASSWORD   App password (Nextcloud: Personal settings → Security)
#   NC_DIR            Folder in that account (default Backups/apex)
#   KEEP_DAYS         Days of backups to keep (default 14)
#   APEX_DIR          The site checkout (default /var/www/apex)
#   RUN_AS            User that runs WP-CLI (default www-data)
#
# --dump-only writes the dump to the current directory and uploads nothing,
# for testing.
set -euo pipefail
umask 077

APEX_DIR=${APEX_DIR:-/var/www/apex}
RUN_AS=${RUN_AS:-www-data}
NC_DIR=${NC_DIR:-Backups/apex}
KEEP_DAYS=${KEEP_DAYS:-14}
PREFIX=apex-db-

log() { echo "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

dump_only=false
[[ ${1:-} == --dump-only ]] && dump_only=true

if ! $dump_only; then
    for v in NC_URL NC_USER NC_APP_PASSWORD; do
        [[ -n ${!v:-} ]] || die "$v is not set"
    done
fi
[[ $KEEP_DAYS =~ ^[0-9]+$ ]] || die "KEEP_DAYS must be a whole number"

wp_cli() {
    if [[ $(id -un) == "$RUN_AS" ]]; then
        (cd "$APEX_DIR" && wp "$@")
    else
        (cd "$APEX_DIR" && runuser -u "$RUN_AS" -- wp "$@")
    fi
}

stamp=$(date -u +%Y%m%d-%H%M%S)
name="$PREFIX$stamp.sql.gz"
if $dump_only; then
    file="$PWD/$name"
else
    tmpdir=$(mktemp -d)
    trap 'rm -rf "$tmpdir"' EXIT
    file="$tmpdir/$name"
fi

# --single-transaction gives a consistent dump without locking tables.
log "Dumping database to $name"
wp_cli db export - --single-transaction --quick | gzip -9 > "$file"
gzip -t "$file" || die "dump is not valid gzip"
zcat "$file" | tail -n 1 | grep -q 'Dump completed' || die "dump looks incomplete (no 'Dump completed' line)"
size=$(stat -c %s "$file")
log "Dump OK ($size bytes)"

if $dump_only; then
    log "Wrote $file (--dump-only, nothing uploaded)"
    exit 0
fi

# curl with the credentials passed on stdin, so they never appear in ps.
nc_curl() {
    printf 'user = "%s:%s"\n' "$NC_USER" "$NC_APP_PASSWORD" |
        curl --config - --silent --show-error --max-time 600 "$@"
}

dav="${NC_URL%/}/remote.php/dav/files/$NC_USER"

# Create each level of NC_DIR. 201 = created, 405 = already there.
path=
IFS=/ read -ra parts <<< "$NC_DIR"
for part in "${parts[@]}"; do
    [[ -n $part ]] || continue
    path+="/$part"
    code=$(nc_curl -o /dev/null -w '%{http_code}' -X MKCOL "$dav$path")
    [[ $code == 201 || $code == 405 ]] || die "could not create $path in Nextcloud (HTTP $code)"
done

log "Uploading to $NC_DIR/$name"
nc_curl --fail -o /dev/null -T "$file" "$dav/$NC_DIR/$name" || die "upload failed"

# Check the upload landed with the right size.
remote_size=$(nc_curl --fail -X PROPFIND -H 'Depth: 0' "$dav/$NC_DIR/$name" |
    grep -o '<d:getcontentlength>[0-9]*' | grep -o '[0-9]*$' || true)
[[ $remote_size == "$size" ]] || die "uploaded size ($remote_size) doesn't match local size ($size)"
log "Upload OK"

# Retention: delete our backups older than KEEP_DAYS, judged by the date in the
# file name. Never deletes the backup just uploaded, and never touches other files.
cutoff=$(date -u -d "-$KEEP_DAYS days" +%Y%m%d)
listing=$(nc_curl --fail -X PROPFIND -H 'Depth: 1' "$dav/$NC_DIR/") || die "could not list $NC_DIR"
deleted=0
while read -r old; do
    day=${old#"$PREFIX"}
    day=${day:0:8}
    if [[ $day < $cutoff && $old != "$name" ]]; then
        nc_curl --fail -o /dev/null -X DELETE "$dav/$NC_DIR/$old" || die "could not delete $old"
        log "Deleted $old"
        deleted=$((deleted + 1))
    fi
done < <(grep -o "<d:href>[^<]*/$PREFIX[0-9]\{8\}-[0-9]\{6\}\.sql\.gz</d:href>" <<< "$listing" |
    sed -E 's#.*/([^/<]+)</d:href>#\1#')

log "Backup complete: $NC_DIR/$name (deleted $deleted older than $KEEP_DAYS days)"
