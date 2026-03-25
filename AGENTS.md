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
 * old/repmgr-sandbox-2020 some info from an old similar project, but which didn't have autofailover. Iterate on that
 * use the dellstore2-normal-1.0.sql file from old as test database 
