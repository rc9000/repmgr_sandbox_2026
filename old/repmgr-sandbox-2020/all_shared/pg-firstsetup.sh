#!/bin/bash 

useradd -u 1001 -m -s /bin/bash postgres 
echo 'PATH=/opt/bitnami/repmgr/bin:$PATH' >> ~postgres/.bashrc
echo 'PATH=/opt/bitnami/postgresql/bin:$PATH' >> ~postgres/.bashrc
apt update
apt -y install vim less
perl -pi  -e 's/local.*/local all all trust/' /opt/bitnami/postgresql/conf/pg_hba.conf
pkill -f -1 bin/postgres
