#!/bin/bash
set -euo pipefail

export PATH=/usr/lib/postgresql/18/bin:/usr/bin:$PATH

NODE_ID="${NODE_ID:?NODE_ID is required}"
NODE_NAME="${NODE_NAME:?NODE_NAME is required}"
NODE_TYPE="${NODE_TYPE:?NODE_TYPE is required}"
PRIMARY_HOST="${PRIMARY_HOST:?PRIMARY_HOST is required}"
DISCOVERY_NODES="${DISCOVERY_NODES:-pg-0 pg-1 pg-w}"
PGDATA="${PGDATA:-/var/lib/postgresql/data}"
REPMGR_DB="${REPMGR_DB:-repmgr}"
REPMGR_USER="${REPMGR_USER:-repmgr}"
REPMGR_PASSWORD="${REPMGR_PASSWORD:?REPMGR_PASSWORD is required}"
POSTGRES_PASSWORD="${POSTGRES_PASSWORD:?POSTGRES_PASSWORD is required}"
TEST_SQL_FILE="${TEST_SQL_FILE:-}"
REPMGR_CONF="/etc/repmgr/repmgr.conf"
POSTGRES_LOG="/var/log/postgresql/postgresql.log"
REPMGR_LOG="/var/log/postgresql/repmgrd.log"
POSTGRES_ALREADY_RUNNING=0

export PGPASSWORD="${REPMGR_PASSWORD}"

log() {
  echo "[$(date -Iseconds)] [$NODE_NAME/$NODE_TYPE] $*"
}

wait_for_postgres() {
  local host="${1:-127.0.0.1}"
  local attempts="${2:-60}"
  local i=0

  until pg_isready -h "$host" -U "$REPMGR_USER" -d "$REPMGR_DB" >/dev/null 2>&1; do
    i=$((i + 1))
    if [ "$i" -ge "$attempts" ]; then
      log "postgres on $host did not become ready"
      return 1
    fi
    sleep 2
  done
}

wait_for_primary() {
  log "waiting for primary at $PRIMARY_HOST"
  wait_for_postgres "$PRIMARY_HOST" 120
}

local_sql() {
  local db="${1}"
  local sql="${2}"
  psql -Atq -h 127.0.0.1 -U "$REPMGR_USER" -d "$db" -c "$sql"
}

write_repmgr_conf() {
  cat > "$REPMGR_CONF" <<EOF
node_id=${NODE_ID}
node_name='${NODE_NAME}'
conninfo='host=${NODE_NAME} user=${REPMGR_USER} dbname=${REPMGR_DB} password=${REPMGR_PASSWORD} connect_timeout=2'
data_directory='${PGDATA}'
pg_bindir='/usr/lib/postgresql/18/bin'
repmgr_bindir='/usr/lib/postgresql/18/bin'
log_level='INFO'
log_file='${REPMGR_LOG}'
use_replication_slots=true
monitor_interval_secs=2
reconnect_attempts=3
reconnect_interval=2
failover=automatic
promote_command='/usr/bin/repmgr standby promote -f ${REPMGR_CONF} --log-to-file'
follow_command='/usr/bin/repmgr standby follow -f ${REPMGR_CONF} --log-to-file --upstream-node-id=%n'
service_start_command='/usr/lib/postgresql/18/bin/pg_ctl -D ${PGDATA} -w start'
service_stop_command='/usr/lib/postgresql/18/bin/pg_ctl -D ${PGDATA} -m fast stop'
service_restart_command='/usr/lib/postgresql/18/bin/pg_ctl -D ${PGDATA} -w restart'
service_reload_command='/usr/lib/postgresql/18/bin/pg_ctl -D ${PGDATA} reload'
service_promote_command='/usr/lib/postgresql/18/bin/pg_ctl -D ${PGDATA} promote'
primary_visibility_consensus=true
location='lab'
EOF
}

configure_postgresql() {
  if ! grep -q "repmgr sandbox settings" "$PGDATA/postgresql.conf"; then
    cat >> "$PGDATA/postgresql.conf" <<'EOF'

# repmgr sandbox settings
listen_addresses = '*'
port = 5432
shared_preload_libraries = 'repmgr'
wal_level = replica
max_wal_senders = 10
max_replication_slots = 10
hot_standby = on
archive_mode = on
archive_command = '/bin/true'
wal_log_hints = on
password_encryption = scram-sha-256
logging_collector = on
log_directory = 'log'
log_filename = 'postgresql-%a.log'
log_line_prefix = '%m [%p] %q%u@%d '
EOF
  fi

  if ! grep -q "repmgr sandbox access" "$PGDATA/pg_hba.conf"; then
    cat >> "$PGDATA/pg_hba.conf" <<'EOF'

# repmgr sandbox access
local   all             all                                     trust
host    all             all             0.0.0.0/0               scram-sha-256
host    replication     repmgr          0.0.0.0/0               scram-sha-256
EOF
  fi
}

run_psql() {
  local db="${1}"
  shift
  psql -v ON_ERROR_STOP=1 -h 127.0.0.1 -U postgres -d "$db" "$@"
}

bootstrap_primary() {
  log "initializing primary data directory"
  initdb -D "$PGDATA" >/dev/null
  configure_postgresql

  pg_ctl -D "$PGDATA" -l "$POSTGRES_LOG" -w start

  run_psql postgres <<SQL
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '${REPMGR_USER}') THEN
    CREATE ROLE ${REPMGR_USER} WITH LOGIN SUPERUSER REPLICATION PASSWORD '${REPMGR_PASSWORD}';
  ELSE
    ALTER ROLE ${REPMGR_USER} WITH LOGIN SUPERUSER REPLICATION PASSWORD '${REPMGR_PASSWORD}';
  END IF;
END
\$\$;
ALTER ROLE postgres WITH PASSWORD '${POSTGRES_PASSWORD}';
ALTER ROLE ${REPMGR_USER} SET search_path TO repmgr, "\$user", public;
SQL

  if ! psql -h 127.0.0.1 -U postgres -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname='${REPMGR_DB}'" | grep -q 1; then
    createdb -h 127.0.0.1 -U postgres -O "$REPMGR_USER" "$REPMGR_DB"
  fi

  psql -h 127.0.0.1 -U "$REPMGR_USER" -d "$REPMGR_DB" -c "CREATE EXTENSION IF NOT EXISTS repmgr;"
  repmgr -f "$REPMGR_CONF" primary register

  if [ -n "$TEST_SQL_FILE" ] && [ -f "$TEST_SQL_FILE" ]; then
    log "loading test dataset from $TEST_SQL_FILE"
    psql -v ON_ERROR_STOP=1 -h 127.0.0.1 -U postgres -d postgres -f "$TEST_SQL_FILE"
  fi

  pg_ctl -D "$PGDATA" -m fast -w stop
}

bootstrap_standby() {
  wait_for_primary
  log "cloning standby from $PRIMARY_HOST"
  repmgr -h "$PRIMARY_HOST" -U "$REPMGR_USER" -d "$REPMGR_DB" -f "$REPMGR_CONF" standby clone --force
  configure_postgresql
}

bootstrap_witness() {
  wait_for_primary
  log "initializing witness data directory"
  initdb -D "$PGDATA" >/dev/null
  configure_postgresql

  pg_ctl -D "$PGDATA" -l "$POSTGRES_LOG" -w start

  run_psql postgres <<SQL
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '${REPMGR_USER}') THEN
    CREATE ROLE ${REPMGR_USER} WITH LOGIN SUPERUSER PASSWORD '${REPMGR_PASSWORD}';
  ELSE
    ALTER ROLE ${REPMGR_USER} WITH LOGIN SUPERUSER PASSWORD '${REPMGR_PASSWORD}';
  END IF;
END
\$\$;
ALTER ROLE postgres WITH PASSWORD '${POSTGRES_PASSWORD}';
ALTER ROLE ${REPMGR_USER} SET search_path TO repmgr, "\$user", public;
SQL

  if ! psql -h 127.0.0.1 -U postgres -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname='${REPMGR_DB}'" | grep -q 1; then
    createdb -h 127.0.0.1 -U postgres -O "$REPMGR_USER" "$REPMGR_DB"
  fi

  psql -h 127.0.0.1 -U "$REPMGR_USER" -d "$REPMGR_DB" -c "CREATE EXTENSION IF NOT EXISTS repmgr;"
  repmgr -f "$REPMGR_CONF" witness register -h "$PRIMARY_HOST" -U "$REPMGR_USER" -d "$REPMGR_DB"

  pg_ctl -D "$PGDATA" -m fast -w stop
}

local_cluster_state() {
  pg_controldata "$PGDATA" | awk -F': *' '/Database cluster state/ {print $2}'
}

discover_current_primary() {
  local host
  local found

  for host in $DISCOVERY_NODES; do
    if [ "$host" = "$NODE_NAME" ]; then
      continue
    fi
    found=$(psql -Atq "host=${host} user=${REPMGR_USER} dbname=${REPMGR_DB} password=${REPMGR_PASSWORD} connect_timeout=2" \
      -c "SELECT node_name FROM repmgr.nodes WHERE active IS TRUE AND type = 'primary' ORDER BY priority DESC, node_id LIMIT 1;" 2>/dev/null || true)
    if [ -n "$found" ]; then
      echo "$found"
      return 0
    fi
  done

  return 1
}

maybe_rejoin_stale_node() {
  local state
  local current_primary

  [ "$NODE_TYPE" = "witness" ] && return 0
  [ ! -s "$PGDATA/PG_VERSION" ] && return 0

  state="$(local_cluster_state || true)"
  current_primary="$(discover_current_primary || true)"

  if [ -n "$current_primary" ] && [ "$current_primary" != "$NODE_NAME" ] && [[ "$state" != *"in recovery"* ]]; then
    log "detected reachable primary $current_primary while local node is not in recovery; rewinding and rejoining"
    repmgr node rejoin -f "$REPMGR_CONF" \
      -d "host=${current_primary} user=${REPMGR_USER} dbname=${REPMGR_DB} password=${REPMGR_PASSWORD} connect_timeout=2" \
      --force-rewind
    POSTGRES_ALREADY_RUNNING=1
  fi
}

ensure_registered() {
  case "$NODE_TYPE" in
    standby)
      if ! repmgr -f "$REPMGR_CONF" cluster show >/dev/null 2>&1; then
        return 0
      fi
      if ! repmgr -f "$REPMGR_CONF" standby register --force >/dev/null 2>&1; then
        true
      fi
      ;;
    witness)
      if ! repmgr -f "$REPMGR_CONF" witness register -h "$(discover_current_primary || echo "$PRIMARY_HOST")" -U "$REPMGR_USER" -d "$REPMGR_DB" >/dev/null 2>&1; then
        true
      fi
      ;;
  esac
}

wait_for_upstream_if_needed() {
  local local_role
  local upstream_name

  local_role="$(local_sql "$REPMGR_DB" "SELECT type FROM repmgr.nodes WHERE node_name = '${NODE_NAME}';" || true)"
  if [ "$local_role" = "primary" ]; then
    return 0
  fi

  upstream_name="$(local_sql "$REPMGR_DB" "SELECT u.node_name FROM repmgr.nodes n LEFT JOIN repmgr.nodes u ON u.node_id = n.upstream_node_id WHERE n.node_name = '${NODE_NAME}';" || true)"
  if [ -n "$upstream_name" ]; then
    log "waiting for upstream node $upstream_name before starting repmgrd"
    wait_for_postgres "$upstream_name" 120
  fi
}

start_services() {
  local pg_pid
  local repmgrd_pid

  if [ "$POSTGRES_ALREADY_RUNNING" = "1" ]; then
    log "postgres is already running after rejoin"
    pg_pid="$(head -n1 "$PGDATA/postmaster.pid")"
  else
    log "starting postgres"
    postgres -D "$PGDATA" >"$POSTGRES_LOG" 2>&1 &
    pg_pid=$!
  fi

  wait_for_postgres 127.0.0.1 120
  ensure_registered
  wait_for_upstream_if_needed

  log "starting repmgrd"
  repmgrd -f "$REPMGR_CONF" --daemonize=false >"$REPMGR_LOG" 2>&1 &
  repmgrd_pid=$!

  cleanup() {
    log "stopping services"
    if kill -0 "$repmgrd_pid" 2>/dev/null; then
      kill "$repmgrd_pid" 2>/dev/null || true
      wait "$repmgrd_pid" 2>/dev/null || true
    fi
    if kill -0 "$pg_pid" 2>/dev/null; then
      pg_ctl -D "$PGDATA" -m fast stop >/dev/null 2>&1 || kill "$pg_pid" 2>/dev/null || true
      wait "$pg_pid" 2>/dev/null || true
    fi
  }

  trap cleanup SIGINT SIGTERM

  wait -n "$pg_pid" "$repmgrd_pid"
  cleanup
}

main() {
  mkdir -p "$PGDATA" /var/log/postgresql /var/run/postgresql /etc/repmgr
  write_repmgr_conf

  if [ ! -s "$PGDATA/PG_VERSION" ]; then
    case "$NODE_TYPE" in
      primary)
        bootstrap_primary
        ;;
      standby)
        bootstrap_standby
        ;;
      witness)
        bootstrap_witness
        ;;
      *)
        log "unsupported NODE_TYPE=$NODE_TYPE"
        exit 1
        ;;
    esac
  else
    maybe_rejoin_stale_node
  fi

  start_services
}

main "$@"
