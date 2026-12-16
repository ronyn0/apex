#!/usr/bin/env bash
# Back up the WordPress database and media uploads to Nextcloud.
#
# Dumps the database with WP-CLI and gzips it, archives web/app/uploads as a
# .tar.gz, uploads both to Nextcloud over WebDAV, then deletes backups there
# that are older than KEEP_DAYS.
#
# On the server this runs as root from a root-owned copy
# (/usr/local/sbin/apex-backup-db), started by apex-backup.timer. Only the dump
# runs as www-data. See README.md, "Backups".
#
# Settings come from the environment (the systemd unit loads
# /etc/apex-backup.env):
#   NC_URL            Nextcloud base URL, e.g. https://ronyn.cx/nextcloud
#   NC_USER           Nextcloud login name
#   NC_APP_PASSWORD   App password (Nextcloud: Personal settings → Security)
#   NC_DIR            Folder in that account (default Backups/Apex)
#   KEEP_DAYS         Days of backups to keep (default 14)
#   APEX_DIR          The site checkout (default /var/www/apex)
#   RUN_AS            User that runs WP-CLI (default www-data)
#
# --dump-only writes both files to the current directory and uploads nothing,
# for testing.
set -euo pipefail
umask 077

APEX_DIR=${APEX_DIR:-/var/www/apex}
RUN_AS=${RUN_AS:-www-data}
NC_DIR=${NC_DIR:-Backups/Apex}
KEEP_DAYS=${KEEP_DAYS:-14}
UPLOADS_DIR="$APEX_DIR/web/app/uploads"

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
[[ -d $UPLOADS_DIR ]] || die "uploads folder $UPLOADS_DIR not found"

wp_cli() {
    if [[ $(id -un) == "$RUN_AS" ]]; then
        (cd "$APEX_DIR" && wp "$@")
    else
        (cd "$APEX_DIR" && runuser -u "$RUN_AS" -- wp "$@")
    fi
}

stamp=$(date -u +%Y%m%d-%H%M%S)
db_name="apex-db-$stamp.sql.gz"
up_name="apex-uploads-$stamp.tar.gz"
if $dump_only; then
    workdir=$PWD
else
    # /var/tmp is on disk; /tmp may be RAM (tmpfs), too small for the uploads.
    workdir=$(mktemp -d -p /var/tmp apex-backup.XXXXXX)
    trap 'rm -rf "$workdir"' EXIT
fi
db_file="$workdir/$db_name"
up_file="$workdir/$up_name"

# --single-transaction gives a consistent dump without locking tables.
log "Dumping database to $db_name"
wp_cli db export - --single-transaction --quick | gzip -9 > "$db_file"
gzip -t "$db_file" || die "dump is not valid gzip"
zcat "$db_file" | tail -n 1 | grep -q 'Dump completed' || die "dump looks incomplete (no 'Dump completed' line)"
log "Dump OK ($(stat -c %s "$db_file") bytes)"

# The archive unpacks to uploads/. tar exits 1 when a file changed while it was
# being read (an upload during the backup); that's only a warning.
log "Archiving uploads to $up_name"
rc=0
tar -C "$(dirname "$UPLOADS_DIR")" -czf "$up_file" "$(basename "$UPLOADS_DIR")" || rc=$?
((rc <= 1)) || die "tar failed (exit $rc)"
((rc == 0)) || log "Warning: some uploads changed while being archived"
tar -tzf "$up_file" > /dev/null || die "uploads archive is not readable"
log "Archive OK ($(stat -c %s "$up_file") bytes, $(tar -tzf "$up_file" | grep -vc '/$') files)"

if $dump_only; then
    log "Wrote $db_file and $up_file (--dump-only, nothing uploaded)"
    exit 0
fi

# curl with the credentials passed on stdin, so they never appear in ps.
nc_curl() {
    printf 'user = "%s:%s"\n' "$NC_USER" "$NC_APP_PASSWORD" |
        curl --config - --silent --show-error --max-time 3600 "$@"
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

# Upload a file, then check it landed with the right size.
upload() {
    local file=$1 name size remote_size
    name=$(basename "$file")
    size=$(stat -c %s "$file")
    log "Uploading to $NC_DIR/$name"
    nc_curl --fail -o /dev/null -T "$file" "$dav/$NC_DIR/$name" || die "upload of $name failed"
    remote_size=$(nc_curl --fail -X PROPFIND -H 'Depth: 0' "$dav/$NC_DIR/$name" |
        grep -o '<d:getcontentlength>[0-9]*' | grep -o '[0-9]*$' || true)
    [[ $remote_size == "$size" ]] || die "$name: uploaded size ($remote_size) doesn't match local size ($size)"
    log "Upload OK"
}
upload "$db_file"
upload "$up_file"

# Retention: delete our backups older than KEEP_DAYS, judged by the date in the
# file name. Never deletes this run's files, and never touches other files.
cutoff=$(date -u -d "-$KEEP_DAYS days" +%Y%m%d)
listing=$(nc_curl --fail -X PROPFIND -H 'Depth: 1' "$dav/$NC_DIR/") || die "could not list $NC_DIR"
deleted=0
while read -r old; do
    day=${old#apex-*-}
    day=${day:0:8}
    if [[ $day < $cutoff && $old != "$db_name" && $old != "$up_name" ]]; then
        nc_curl --fail -o /dev/null -X DELETE "$dav/$NC_DIR/$old" || die "could not delete $old"
        log "Deleted $old"
        deleted=$((deleted + 1))
    fi
done < <(grep -oE "<d:href>[^<]*/apex-(db-[0-9]{8}-[0-9]{6}\.sql|uploads-[0-9]{8}-[0-9]{6}\.tar)\.gz</d:href>" <<< "$listing" |
    sed -E 's#.*/([^/<]+)</d:href>#\1#')

log "Backup complete: $NC_DIR/$db_name and $up_name (deleted $deleted older than $KEEP_DAYS days)"
