# repmgr sandbox

## docker-compose 

 * `docker-compose up` to build and start containers
   * `pg-0/docker-entrypoint-initdb.d/*.{sql,sh}` to load data into primary
 * `docker-compose down` to stop and remove containers
 * `docker-compose stop` to stop containers but keep the data
 * `docker-compose exec -u (root|postgres) (pg-0|pg-1|client) /bin/bash` for a shell

### post-up manual changes both nodes

``` 
docker-compose exec -u root pg-0|pg-1 /all_shared/pg-firstsetup.sh
``` 

## repmgr 

## POC Task list

### Verify repmgr working, showing sync delay, status etc

see SUSE_AWS.md

### Test multi-node connection string and Failover

#### Python psycopg

apt install python3-psycopg2

#### Perl DBI

apt update
apt -y install libdbd-pg-perl postgresql-client vim
client:/all_shared# ./perl_example.pl 

#### PHP pg_connect

apt install php-pgsql php-cli
client:/all_shared# php php_example.php 

### Perform intentional switchover

### Perform intentional switchback

### Promote secondary, bring old master online

what happens? both writeable?
https://repmgr.org/docs/current/promoting-standby.html

### Verify need for wal archiving in longer outage

No longer required with replication slots: https://www.2ndquadrant.com/en/blog/postgresql-9-4-slots/
The slot prevents master pg_xlog to be deleted when the slaves have not caught up.
pg_xlog size should be monitored.

 

