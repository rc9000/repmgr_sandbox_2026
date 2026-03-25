#!/usr/bin/perl

use warnings;
use strict;
use DBI;
use Data::Dumper;

my $dbh = DBI -> connect("dbi:Pg:dbname=dellstore;host=pg-0,pg-1;port=5432",  
                            "postgres",
                            "pw",
                            {AutoCommit => 1, RaiseError => 1}
                         ) or die $DBI::errstr;

my $r = $dbh->selectall_hashref(
    "
    select pid, 'master' as replica, application_name, state from pg_stat_replication
        union
    select pid, 'slave' as replica, sender_host, status from pg_stat_wal_receiver 
    ", q/pid/);
print Dumper $r;

my $t = time();
my $c = "Category_$t";
$dbh->do("insert into categories (category, categoryname) values ($t, '$c');");