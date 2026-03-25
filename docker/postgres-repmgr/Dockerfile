FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl gnupg gosu lsb-release tini \
    && mkdir -p /usr/share/keyrings \
    && curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc | gpg --dearmor -o /usr/share/keyrings/postgresql.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/postgresql.gpg] https://apt.postgresql.org/pub/repos/apt bookworm-pgdg main" > /etc/apt/sources.list.d/pgdg.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends postgresql-18 postgresql-client-18 postgresql-18-repmgr procps rsync \
    && rm -f /usr/sbin/policy-rc.d \
    && pg_dropcluster --stop 18 main || true \
    && rm -rf /var/lib/apt/lists/*

ENV PATH=/usr/lib/postgresql/18/bin:/usr/bin:$PATH

RUN mkdir -p /var/lib/postgresql/data /var/log/postgresql /var/run/postgresql /etc/repmgr \
    && chown -R postgres:postgres /var/lib/postgresql /var/log/postgresql /var/run/postgresql /etc/repmgr

COPY docker/postgres-repmgr/root-entrypoint.sh /usr/local/bin/root-entrypoint.sh
COPY docker/postgres-repmgr/repmgr-node.sh /usr/local/bin/repmgr-node.sh

RUN chmod 755 /usr/local/bin/root-entrypoint.sh /usr/local/bin/repmgr-node.sh

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/root-entrypoint.sh"]
