<?php

$conn_string = "host=pg-0,pg-1 port=5432 dbname=dellstore user=postgres password=postgrespass target_session_attrs=read-write";
$conn = pg_connect($conn_string);
$result = pg_query($conn, 
    "
    select pid, 'master' as replica, application_name, state from pg_stat_replication
        union
    select pid, 'slave' as replica, sender_host, status from pg_stat_wal_receiver 
    "
);

while ($row = pg_fetch_assoc($result)) {
    print_r($row);
}
?>
