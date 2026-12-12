#!/bin/bash

export TESTS="x_json_index x_json_non_index"
export DATADIR="/data/cbench/datadir"
export MYSQL="mariadb"

run_installed.sh $*

