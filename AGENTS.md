# Main Goal

Your task is to build a repmgr Postgres automatic failover sandbox in dockr-compose. Use repmgrd to this effect.

 * use postgres 18
 * make 4 containers:
   * pg-0 (starts as primary)
   * pg-1 (starts as standby)
   * pg-w the witness db for repmgrd
   * client to run test programs
 * use debian in the containers

# Help

 * repmgr.html is the full documentation
 * use the local `seed/dellstore2-normal-1.0.sql` file as test database
