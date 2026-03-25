# repmgr PostgreSQL 18 sandbox

This repo now contains a Debian-based `docker compose` sandbox for automatic PostgreSQL failover with `repmgrd`.

## Topology

The compose stack starts four containers:

- `pg-0`: primary at boot
- `pg-1`: physical standby cloned from `pg-0`
- `pg-w`: witness node for `repmgrd`
- `client`: Debian toolbox with `psql`, Python, Perl, and PHP PostgreSQL clients

The primary loads the Dell Store sample database from `seed/dellstore2-normal-1.0.sql`.

## Bring it up

```bash
docker-compose up --build -d
docker-compose ps
docker-compose logs -f pg-0 pg-1 pg-w
```

Check cluster state:

```bash
docker-compose exec -u postgres pg-0 repmgr -f /etc/repmgr/repmgr.conf cluster show
docker-compose exec -u postgres pg-0 repmgr -f /etc/repmgr/repmgr.conf service status
```

Example `cluster show` output after a fresh start:

```text
 ID | Name | Role    | Status    | Upstream | Location | Priority | Timeline | Connection string
----+------+---------+-----------+----------+----------+----------+----------+---------------------------------------------------------------------------
 1  | pg-0 | primary | * running |          | lab      | 100      | 1        | host=pg-0 user=repmgr dbname=repmgr password=repmgrpass connect_timeout=2
 2  | pg-1 | standby |   running | pg-0     | lab      | 100      | 1        | host=pg-1 user=repmgr dbname=repmgr password=repmgrpass connect_timeout=2
 3  | pg-w | witness | * running | pg-0     | lab      | 0        | n/a      | host=pg-w user=repmgr dbname=repmgr password=repmgrpass connect_timeout=2
```

Check the sample database:

```bash
docker-compose exec pg-0 psql -U postgres -d dellstore -c "select count(*) from products;"
docker-compose exec pg-1 psql -U postgres -d dellstore -c "select pg_is_in_recovery();"
```

## Automatic failover demo

Stop the primary container:

```bash
docker-compose stop pg-0
docker-compose logs -f pg-1 pg-w
```

Within a few seconds, `repmgrd` should promote `pg-1`. Verify:

```bash
docker-compose exec -u postgres pg-1 repmgr -f /etc/repmgr/repmgr.conf cluster show
docker-compose exec pg-1 psql -U postgres -d postgres -c "select pg_is_in_recovery();"
```

Example `cluster show` output after `pg-0` fails and `pg-1` is promoted:

```text
 ID | Name | Role    | Status    | Upstream | Location | Priority | Timeline | Connection string
----+------+---------+-----------+----------+----------+----------+----------+---------------------------------------------------------------------------
 1  | pg-0 | primary | - failed  | ?        | lab      | 100      |          | host=pg-0 user=repmgr dbname=repmgr password=repmgrpass connect_timeout=2
 2  | pg-1 | primary | * running |          | lab      | 100      | 2        | host=pg-1 user=repmgr dbname=repmgr password=repmgrpass connect_timeout=2
 3  | pg-w | witness | * running | pg-1     | lab      | 0        | n/a      | host=pg-w user=repmgr dbname=repmgr password=repmgrpass connect_timeout=2
```

`pg_is_in_recovery()` should be `f` on `pg-1` after promotion.

## Manual switchover note

This sandbox does not install or configure SSH between the database containers.

Automatic failover with `repmgrd` works without SSH in this setup, but `repmgr standby switchover` does not. If you try a manual switchover command, `repmgr` will fail when it attempts to connect to the current primary over SSH to perform the remote control steps.

## Bringing the old primary back

Start `pg-0` again:

```bash
docker-compose start pg-0
docker-compose logs -f pg-0
```

The container startup script checks whether another primary is already active. If so, it runs `repmgr node rejoin --force-rewind` before PostgreSQL starts, so `pg-0` rejoins as a standby instead of coming back writable.

Verify the healed cluster:

```bash
docker-compose exec -u postgres pg-1 repmgr -f /etc/repmgr/repmgr.conf cluster show
docker-compose exec pg-0 psql -U postgres -d postgres -c "select pg_is_in_recovery();"
```

### If the old primary was killed with `kill -9`

In that case `pg_rewind` can be blocked by a stale `postmaster.pid` left in `pg-0`'s data directory. If `pg-0` exits with an error mentioning `lock file "postmaster.pid" already exists`, remove the stale PID file and start it again:

```bash
docker-compose run --rm --no-deps --entrypoint bash pg-0 -lc 'rm -f /var/lib/postgresql/data/postmaster.pid'
docker-compose up -d pg-0
docker-compose logs -f pg-0
```

Then verify it rejoined as a standby:

```bash
docker-compose exec -u postgres pg-1 repmgr -f /etc/repmgr/repmgr.conf cluster show
docker-compose exec pg-0 psql -U postgres -d postgres -c "select pg_is_in_recovery();"
```

## Client container

Shell into the client:

```bash
docker-compose exec client bash
```

Available tools:

- `psql`
- `python3` with `psycopg2`
- `perl` with `DBD::Pg`
- `php` with `pgsql`

Example client programs are mounted at `/examples`.

- `/examples/python_example.py`
- `/examples/perl_example.pl`
- `/examples/php_example.php`

## Multi-host client connections

Use a host list and `target_session_attrs=read-write` so the driver connects to whichever node is currently primary.

Current service hostnames on the Docker network:

- `pg-0`
- `pg-1`

The witness `pg-w` is not an application target.

### Python

Inside the `client` container, `psycopg2` can use a libpq-style DSN:

```python
import psycopg2

conn = psycopg2.connect(
    "host=pg-0,pg-1 "
    "port=5432 "
    "dbname=dellstore "
    "user=postgres "
    "password=postgrespass "
    "target_session_attrs=read-write"
)

with conn, conn.cursor() as cur:
    cur.execute("select inet_server_addr(), pg_is_in_recovery()")
    print(cur.fetchone())
```

You can also use keyword arguments:

```python
import psycopg2

conn = psycopg2.connect(
    host="pg-0,pg-1",
    port=5432,
    dbname="dellstore",
    user="postgres",
    password="postgrespass",
    target_session_attrs="read-write",
)
```

### Java JDBC

With `postgresql.jar`, use a JDBC URL with both database hosts and `targetSessionAttrs=read-write`:

```java
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.ResultSet;
import java.sql.Statement;

public class Demo {
    public static void main(String[] args) throws Exception {
        String url =
            "jdbc:postgresql://pg-0:5432,pg-1:5432/dellstore" +
            "?targetSessionAttrs=read-write" +
            "&user=postgres" +
            "&password=postgrespass";

        try (Connection conn = DriverManager.getConnection(url);
             Statement stmt = conn.createStatement();
             ResultSet rs = stmt.executeQuery(
                 "select inet_server_addr(), pg_is_in_recovery()")) {
            while (rs.next()) {
                System.out.println(rs.getString(1) + " " + rs.getBoolean(2));
            }
        }
    }
}
```

If you prefer `Properties`:

```java
import java.sql.Connection;
import java.sql.DriverManager;
import java.util.Properties;

Properties props = new Properties();
props.setProperty("user", "postgres");
props.setProperty("password", "postgrespass");
props.setProperty("targetSessionAttrs", "read-write");

Connection conn = DriverManager.getConnection(
    "jdbc:postgresql://pg-0:5432,pg-1:5432/dellstore",
    props
);
```

## Reset

To remove containers and all PostgreSQL data volumes:

```bash
docker-compose down -v
```
