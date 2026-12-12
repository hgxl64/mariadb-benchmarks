#!/bin/bash

source rt_functions.sh
source ${RT_HOME}/config/global

# -------------------
# configuration
# -------------------
export ENGINE=InnoDB
export TABLES=1
export ROWS=100000
export LUA_PREPARE=json_point_select.lua
export LUA_ARGS_PREPARE="--json_doc_size=medium --use_virtual_index=true"
export SUBTESTS=( "point_select" "point_select_full" "search" "update" )
export LUA_ARGS_RUN="--rand-type=uniform --histogram --use_virtual_index=true"
export THREADS="1 2 4 8 16"
export RUNTIME=120
export REPORT=2


# -------------------
# command line processing
# -------------------

USAGE="usage: $0

run regression test $(basename $PWD)'
Options:
    --installed
"

COMMAND_LINE="$@"

while [[ $# > 0 ]] ; do
    key="$1"; shift;
    case ${key} in
        --installed)    INSTALLED=1;;
        -h|--help)      error "$USAGE"; exit 1;;
        *)  msg "Invalid input switch: $key"; msg "COMMAND_LINE = ${COMMAND_LINE}"; error "${USAGE}";;
    esac
done


# -------------------
# setup logdir
# -------------------

TEST_NAME=$(basename $PWD)
if [[ ! ${LOGDIRECTORY} ]]
then
    export LOGDIRECTORY=${RT_LOG_HOME}/$(date +%y%m%d.%H%M%S%3N).${TEST_NAME}.load
else
    LOGDIRECTORY=${LOGDIRECTORY}/${TEST_NAME}.load
fi
mkdir -p ${LOGDIRECTORY}


# -------------------
# load stage
# -------------------

{
    if [[ ${INSTALLED} -ne 1 ]]
    then
        info $(date --utc "+%F %T   starting server from '${TARGETDIR}'")
        start_server > ${LOGDIRECTORY}/start.server.log 2>&1
    fi

    info $(date --utc "+%F %T   loading data set")
    {
        collect_server_stats before

        $MYSQL -S $SOCKET -u root -e "DROP DATABASE IF EXISTS sbtest"
        $MYSQL -S $SOCKET -u root -e "CREATE DATABASE sbtest"
        $SYSBENCH ${RT_HOME}/lua/${LUA_PREPARE} ${LUA_ARGS_PREPARE} \
          --tables=$TABLES --table-size=$ROWS  \
          --mysql-socket=$SOCKET --mysql-user=root prepare
        [[ ${ENGINE} == "InnoDB" ]] && checkpoint_innodb

        collect_server_stats after

    } 2>&1 > ${LOGDIRECTORY}/prepare.log


    # -------------------
    # run subtests
    # -------------------

    for SUBTEST in ${SUBTESTS[*]}
    do
        {
            LOGDIRECTORY=$(dirname ${LOGDIRECTORY})/${TEST_NAME}.${SUBTEST}
            mkdir -p ${LOGDIRECTORY}

            {
                info $(date --utc "+%F %T   executing subtest ${SUBTEST}")

                if [[ ${DUMP_STATUS:-0} -eq 1 ]]
                then
                    debug -n "[status dumps active] "
                fi
                if [[ ${DUMP_PFS:-0} -eq 1 ]]
                then
                    info -n "[PFS dumps active] "
                fi
                if [[ ${DUMP_PERF:-0} -eq 1 ]]
                then
                    info "[perf dumps active]"
                fi

                collect_server_stats before

                #run benchmark
                echo -e "thds \ttps \tmin \tavg \tmax \t95th \t25th \tmedian \t75th" > ${LOGDIRECTORY}/summary.log

                info -n $(date --utc "+%F %T   running sysbench (${THREADS} thds):")
                for thread in $THREADS
                do
                    info -n " ${thread} ..."
                    numactl ${CPU_MASK_SYSBENCH:-"--all"} iostat -mx $REPORT $(($RUNTIME/$REPORT+1))  >> ${LOGDIRECTORY}/iostat.$thread.log &
                    PIDLIST=$!
                    if [[ ${DUMP_STATUS:-0} -eq 1 ]]
                    then
                        numactl ${CPU_MASK_SYSBENCH:-"--all"} dump_status.sh >> ${LOGDIRECTORY}/status.$thread.log &
                        PIDLIST="$PIDLIST $!"
                    fi
                    if [[ ${DUMP_PFS:-0} -eq 1 ]]
                    then
                        numactl ${CPU_MASK_SYSBENCH:-"--all"} dump_pfs.sh >> ${LOGDIRECTORY}/pfs.$thread.log &
                        PIDLIST="$PIDLIST $!"
                    fi
                    if [[ ${DUMP_PERF:-0} -eq 1 ]]
                    then
                        numactl ${CPU_MASK_SYSBENCH:-"--all"} dump_perf.sh ${LOGDIRECTORY}/perf.$thread.data >> ${LOGDIRECTORY}/perf.$thread.log 2>&1 &
                        PIDLIST="$PIDLIST $!"
                    fi

                    numactl ${CPU_MASK_SYSBENCH:-"--all"} ${SYSBENCH} ${RT_HOME}/lua/json_${SUBTEST}.lua ${LUA_ARGS_RUN} \
                      --tables=$TABLES --table-size=$ROWS --threads=$thread \
                      --report-interval=$REPORT --time=$RUNTIME --forced-shutdown=60 --events=0 \
                      --mysql-socket=$SOCKET --mysql-user=root run 2>&1 > ${LOGDIRECTORY}/sysbench.$thread.log

                    wait $PIDLIST
                    summarize_sysbench ${LOGDIRECTORY}/sysbench.$thread.log >> ${LOGDIRECTORY}/summary.log
                    if [[ ${SUBTEST} == "update" ]]
                    then
                        checkpoint_innodb > ${LOGDIRECTORY}/checkpoint.$thread.log
                    fi
                done
                info " end"

                collect_server_stats after

                echo "TIMESTEP=$REPORT" >  ${LOGDIRECTORY}/POSTPROCESS
                echo "RUNTIME=$RUNTIME" >> ${LOGDIRECTORY}/POSTPROCESS
                echo "ENGINE=$ENGINE"   >> ${LOGDIRECTORY}/POSTPROCESS
                echo "THREADS=$THREADS" >> ${LOGDIRECTORY}/POSTPROCESS
                if [[ ${SUBTEST} == "update" ]]
                then
                    echo "WRITES=yes"   >> ${LOGDIRECTORY}/POSTPROCESS
                fi

                for f in DESC my.cnf runme.sh
                do
                    [[ -e $f ]] && cp $f ${LOGDIRECTORY}/
                done

            } 2>&1 | tee ${LOGDIRECTORY}/${TEST_NAME}.${SUBTEST}.log
        }
    done

    # -------------------
    # cleanup
    # -------------------

    if [[ ${INSTALLED} -ne 1 ]]
    then
        info $(date --utc "+%F %T   stopping server")
        stop_server > ${LOGDIRECTORY}/stop.server.log 2>&1
    else
        info $(date --utc "+%F %T   cleaning up")
        $MYSQL -S $SOCKET -u root -e "DROP DATABASE IF EXISTS sbtest"
    fi

    for f in DESC my.cnf runme.sh
    do
        [[ -e $f ]] && cp $f ${LOGDIRECTORY}/
    done

} 2>&1 | tee --append ${LOGDIRECTORY}/${TEST_NAME}.load.log

