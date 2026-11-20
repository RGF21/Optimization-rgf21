#!/bin/sh
# Daily SQLite backup (crontab: 15 4 * * * /opt/cali-premium-bot/deploy/backup-db.sh)
set -e
DIR=/opt/cali-premium-bot/data
mkdir -p "$DIR/backups"
sqlite3 "$DIR/premium.db" ".backup '$DIR/backups/premium-$(date +%F).db'"
find "$DIR/backups" -name 'premium-*.db' -mtime +30 -delete
