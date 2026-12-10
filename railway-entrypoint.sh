#!/bin/sh
set -eu

echo '[civicrm-railway] Runtime entrypoint active.' >&2

if [ "${RAILWAY_VOLUME_MOUNT_PATH:-}" != /data ] || [ ! -d /data ]; then
  echo 'Attach a Railway volume to this web service at /data before starting CiviCRM.' >&2
  exit 1
fi

umask 027
for dir in private public ext; do
  dest="/data/$dir"
  if [ -L "$dest" ] || { [ -e "$dest" ] && [ ! -d "$dest" ]; }; then
    echo "Expected a real directory at $dest; refusing to overwrite it." >&2
    exit 1
  fi
  if [ ! -d "$dest" ]; then
    stage=$(mktemp -d "/data/.civicrm-$dir.XXXXXX")
    cp -a "/opt/civicrm-volume-seed/$dir/." "$stage/"
    chown www-data:www-data "$stage"
    if [ "$dir" = private ]; then chmod 0750 "$stage"; fi
    mv -T "$stage" "$dest"
  fi
  if ! runuser -u www-data -- test -w "$dest"; then
    echo "CiviCRM's www-data user cannot write to $dest." >&2
    exit 1
  fi
done

if [ "${1:-}" = apache2-foreground ]; then
  # Use the same config tree for module maintenance, the preflight and startup.
  export APACHE_CONFDIR=/etc/apache2 APACHE_ENVVARS=/etc/apache2/envvars
  unset APACHE_MODS_AVAILABLE APACHE_MODS_ENABLED
  a2dismod -q mpm_event mpm_worker
  a2enmod -q mpm_prefork

  shift
  set -- apache2-foreground -d "$APACHE_CONFDIR" -f "$APACHE_CONFDIR/apache2.conf" "$@"
  if ! modules=$("$@" -M); then
    echo '[civicrm-railway] Runtime Apache config check failed.' >&2
    "$@" -t -D DUMP_INCLUDES || true
    exit 1
  fi
  mpm=$(printf '%s\n' "$modules" | grep -E '^[[:space:]]*mpm_.*_module[[:space:]]' || true)
  if [ "$(printf '%s\n' "$mpm" | wc -l)" -ne 1 ] ||
     ! printf '%s\n' "$mpm" | grep -Eq '^[[:space:]]*mpm_prefork_module[[:space:]]'; then
    printf '[civicrm-railway] Expected prefork as the only MPM; got: %s\n' "$mpm" >&2
    exit 1
  fi
  echo '[civicrm-railway] Runtime Apache config OK: prefork only.' >&2

  if [ "${CIVICRM_CRON_ENABLED:-1}" = 1 ]; then
    runuser -u www-data -- /usr/local/bin/supercronic -split-logs /etc/civicrm.crontab &
    echo '[civicrm-railway] Started CiviCRM cron (every 5 minutes).'
  fi
fi

exec civicrm-docker-entrypoint "$@"
