#!/bin/bash

export TESTS="x_oltp_update_index"

EARLY_VERSIONS="mariadb-10.4.34"
VERSIONS="mariadb-10.5.29 mariadb-10.6.28 mariadb-10.11.20 mariadb-11.4.14 mariadb-11.8.10 mariadb-13.2.1"

#--------------------------------------------------------------

#one NUMA node
export CPU_MASK_MYSQLD="-m 1 -N 1"
export CPU_MASK_SYSBENCH="--all"
export NCPU=20
export RT_LOG_HOME=${HOME}/regressiontest/log/MDEV-39272/1socket

for v in ${EARLY_VERSIONS}
do
    #the maria* aliases don't exist yet
    export MYSQL=mysql
    export MYSQLD=mysqld
    export MYSQLADMIN=mysqladmin
    export MYSQLD_SAFE=mysqld_safe
    export MYSQL_INSTALL_DB=mysql_install_db
    #does not compile with openssl
    export SSL=bundled

    run_community_git.sh --tag ${v} --branch release --commit ${v} --force

    unset MYSQL MYSQLD MYSQLADMIN MYSQLD_SAFE MYSQL_INSTALL_DB SSL
done

for v in ${VERSIONS}
do
    run_community_git.sh --tag ${v} --branch release --commit ${v} --force
done

( cd ${RT_LOG_HOME}
  comparison_plot.sh --tag --host "cheetah02, 1 socket" --plot ../comparison-1socket.pdf *.regressiontest.*
)

#--------------------------------------------------------------

#full server
export CPU_MASK_MYSQLD="--all"
export CPU_MASK_SYSBENCH="--all"
export NCPU=40
export RT_LOG_HOME=${HOME}/regressiontest/log/MDEV-39272/2socket

for v in ${EARLY_VERSIONS}
do
    #the maria* aliases don't exist yet
    export MYSQL=mysql
    export MYSQLD=mysqld
    export MYSQLADMIN=mysqladmin
    export MYSQLD_SAFE=mysqld_safe
    export MYSQL_INSTALL_DB=mysql_install_db
    #does not compile with openssl
    export SSL=bundled

    run_community_git.sh --tag ${v} --branch release --commit ${v} --force

    unset MYSQL MYSQLD MYSQLADMIN MYSQLD_SAFE MYSQL_INSTALL_DB SSL
done

for v in ${VERSIONS}
do
    run_community_git.sh --tag ${v} --branch release --commit ${v} --force
done

( cd ${RT_LOG_HOME}
  comparison_plot.sh --tag --host "cheetah02, 2 sockets" --plot ../comparison-2socket.pdf *.regressiontest.*
)

