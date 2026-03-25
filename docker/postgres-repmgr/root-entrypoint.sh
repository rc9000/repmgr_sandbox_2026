#!/bin/bash
set -euo pipefail

mkdir -p "${PGDATA:-/var/lib/postgresql/data}" /var/log/postgresql /var/run/postgresql /etc/repmgr
chown -R postgres:postgres "${PGDATA:-/var/lib/postgresql/data}" /var/log/postgresql /var/run/postgresql /etc/repmgr

exec gosu postgres /usr/local/bin/repmgr-node.sh
