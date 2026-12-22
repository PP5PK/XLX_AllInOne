#!/bin/bash
# Sets the owner and mode of every file of the reflector. Run by installer.sh,
# and by hand if permissions get mixed up: sudo bash scripts/reset_permissions.sh
set -euo pipefail

XLXDIR="/xlxd"
WEBDIR="/var/www/html/xlxd"
WEBUSER="${WEBUSER:-www-data}"

if [ "$(id -u)" -ne 0 ]; then
    echo "This script must be run as root."
    exit 1
fi

# A group set on purpose on xlxd.ini, for example for a bot, is kept
INIGROUP="root"
if [ -f "$XLXDIR/xlxd.ini" ]; then
    INIGROUP=$(stat -c %G "$XLXDIR/xlxd.ini")
    [ "$INIGROUP" != "$WEBUSER" ] || INIGROUP="root"
fi

# Everything in /xlxd belongs to root, which runs the programs. xlxd.ini is left
# out of the general rule so it is never readable by others, not even briefly.
find "$XLXDIR" ! -name 'xlxd.ini*' -exec chown -h root:root {} +
find "$XLXDIR" -type d -exec chmod 755 {} +
find "$XLXDIR" -type f ! -name 'xlxd.ini*' -exec chmod 644 {} +
for f in xlxd xlxecho xlx_log.sh; do
    if [ -f "$XLXDIR/$f" ]; then
        chmod 755 "$XLXDIR/$f"
    fi
done
if [ -d "$XLXDIR/users_db" ]; then
    find "$XLXDIR/users_db" -type f -name '*.sh' -exec chmod 755 {} +
fi

# xlxd.ini can hold the JSON monitor API key
if [ -f "$XLXDIR/xlxd.ini" ]; then
    chown "root:$INIGROUP" "$XLXDIR/xlxd.ini"
    if [ "$INIGROUP" == "root" ]; then
        chmod 600 "$XLXDIR/xlxd.ini"
    else
        chmod 640 "$XLXDIR/xlxd.ini"
    fi
fi

# The only files in /xlxd written by the dashboard
for f in callinghome.php lastcallhome.php; do
    if [ -f "$XLXDIR/$f" ]; then
        chown "$WEBUSER:$WEBUSER" "$XLXDIR/$f"
    fi
done

# Dashboard
if [ -d "$WEBDIR" ]; then
    chown -R "$WEBUSER:$WEBUSER" "$WEBDIR"
    find "$WEBDIR" -type d -exec chmod 755 {} +
    find "$WEBDIR" -type f -exec chmod 644 {} +
fi

echo "Permissions set."
