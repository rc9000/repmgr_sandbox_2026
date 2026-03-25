#!/usr/bin/python3
import psycopg2
import psycopg2.extras

conn = psycopg2.connect(
    "dbname=dellstore user=postgres password=postgrespass "
    "host=pg-0,pg-1 target_session_attrs=read-write"
)

cur = conn.cursor(cursor_factory=psycopg2.extras.RealDictCursor)
cur.execute("""
    select pid, 'master' as replica, application_name, state from pg_stat_replication
        union
    select pid, 'slave' as replica, sender_host, status from pg_stat_wal_receiver 
""")
for r in cur:
    print(r)
