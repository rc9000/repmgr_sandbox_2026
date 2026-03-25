# Experiments with SLES 12.5 on AWS Instances (rpg1, rpg2)

## Installation


zypper addrepo https://download.postgresql.org/pub/repos/zypp/repo/pgdg-sles-12.repo
zypper install postgresql12 postgresql12-server postgresql12-contrib postgresql12-devel postgresql12-libs postgresql12-docs
zypper install repmgr12 # also from the pgdg-12 repo

with install -d, packages can also just be downloaded into /var/cache/zypp/packages/pgdg-12/*.rpm, 
in case we can't add the repo at BIT

### Init primary DB
postgres@rpg1:~> cat .bashrc
export PGDATA=/data/postgres/DM/pgdata
export PATH=/usr/pgsql-12/bin:$PATH


/usr/pgsql-12/bin/initdb /data/postgres/DM/pgdata
edit postgresql.conf according to doc
paste dellstore

postgres@rpg1:~> createuser -s repmgr
postgres@rpg1:~> createdb repmgr -O repmgr
postgres@rpg1:~> psql
postgres=#  ALTER USER repmgr SET search_path TO repmgr, "$user", public;
ALTER ROLE

rpg2: 
   10  cd /data/postgres/DM/
   12  mkdir pgdata
   13  chmod 700 pgdata


postgres@rpg1:/data/postgres/DM/repmgr> cat repmgr.conf
node_id=1
node_name='rpg1'
conninfo='host=rpg1 user=repmgr dbname=repmgr connect_timeout=2'
data_directory='/data/postgres/DM/pgdata'
pg_bindir='/usr/pgsql-12/bin'


sql for verification

on master
select * from pg_replication_slots ;
SELECT * FROM pg_stat_replication;
on slave
dellstore=# select * from pg_stat_wal_receiver;

recovery.conf is gone in postgres 12, it is appended to postgresql.auto.conf, e.g.

primary_conninfo = 'host=rpg1 user=repmgr application_name=rpg2 connect_timeout=2'
recovery_target_timeline = 'latest'
primary_slot_name = 'repmgr_slot_2'

Similarily, pg_xlog is now pg_wal


systemd unit file, moved from pg_ctl to systemd:
rpg1:/etc/systemd/system # cat postgresql.service
[Unit]
Description=PostgreSQL database server
Documentation=man:postgres(1)

[Service]
Type=notify
User=postgres
ExecStart=/usr/pgsql-12/bin/postgres -D /data/postgres/DM/pgdata
ExecReload=/bin/kill -HUP $MAINPID
KillMode=mixed
KillSignal=SIGINT
TimeoutSec=0

[Install]
WantedBy=multi-user.target


for repmgr commands:
rpg1:/etc/sudoers.d # cat 01-postgres
Defaults:postgres !requiretty
postgres ALL = NOPASSWD: /usr/bin/systemctl stop postgresql, \
  /usr/bin/systemctl start postgresql, \
  /usr/bin/systemctl restart postgresql, \
  /usr/bin/systemctl status postgresql, \
  /usr/bin/systemctl reload postgresql

switch over: always on secondary

postgres@rpg2:~> repmgr standby switchover -f $REPCONF 
NOTICE: executing switchover on node "rpg2" (ID: 2)
NOTICE: local node "rpg2" (ID: 2) will be promoted to primary; current primary "rpg1" (ID: 1) will be demoted to standby
NOTICE: stopping current primary node "rpg1" (ID: 1)
NOTICE: issuing CHECKPOINT
DETAIL: executing server command "sudo systemctl stop postgresql"
INFO: checking for primary shutdown; 1 of 60 attempts ("shutdown_check_timeout")
NOTICE: current primary has been cleanly shut down at location 0/E000028
NOTICE: promoting standby to primary
DETAIL: promoting server "rpg2" (ID: 2) using pg_promote()
NOTICE: waiting up to 60 seconds (parameter "promote_check_timeout") for promotion to complete
NOTICE: STANDBY PROMOTE successful
DETAIL: server "rpg2" (ID: 2) was successfully promoted to primary
INFO: local node 1 can attach to rejoin target node 2
DETAIL: local node's recovery point: 0/E000028; rejoin target node's fork point: 0/E0000A0
NOTICE: setting node 1's upstream to node 2
WARNING: unable to ping "host=rpg1 user=repmgr dbname=repmgr connect_timeout=2"
DETAIL: PQping() returned "PQPING_NO_RESPONSE"
NOTICE: starting server using "sudo systemctl start postgresql"
INFO: waiting for node "rpg1" (ID: 1) to connect to new primary; 1 of max 60 attempts
DETAIL: checking for record in node "rpg2"'s "pg_stat_replication" table where "application_name" is "rpg1"
NOTICE: replication slot "repmgr_slot_2" deleted on node 1
NOTICE: NODE REJOIN successful
DETAIL: node 1 is now attached to node 2
NOTICE: switchover was successful
DETAIL: node "rpg2" is now primary and node "rpg1" is attached as standby
NOTICE: STANDBY SWITCHOVER has completed successfully

Issue: serverlist s1,s2 is ok for readonly, for rw old primary should be shut down