#!/bin/bash
#
# create a comparison plot from a list of named directories
#
# Axel "XL" Schwenke for MariaDB

#set -x

# unconditional message
msg() {
    echo "$@"
}


# message ist only displayed when $VERBOSE >= 1
info() {
    [[ ${VERBOSE:-0} -gt 0 ]] && echo "$@"
}


# message ist only displayed when $VERBOSE >= 2
debug() {
    [[ ${VERBOSE:-0} -gt 1 ]] && echo "$@"
}


# message and exit the script/block
error() {
    echo "$@"
    exit 1
}


# -------------------
# command line processing
# -------------------

COMMAND_LINE="$@"
RUNHOST="(unknown)"
OUTFILE=plot.pdf
unset RESULTS

while [[ $# > 0 ]] ; do
    arg="$1"; shift;
    case ${arg} in
        --host)         RUNHOST="$1"; shift;;
        --plot)         OUTFILE="$1"; shift;;
        --keep)         KEEP=1;;
        --tag)          PREFER_TAG=1;;
        --colors)       COLORS="$1"; shift;;
        --grid)         GRID=1;;
        *) if [[ -d ${arg} ]]
           then
               RESULTS+=( ${arg} )
           else
               error "'$arg' is not a directory!"
           fi
           ;;
    esac
done

[[ ${RESULTS[0]} ]] || error "no result dir(s) given!"
[[ ${TESTS} ]] || TESTS=$(find ${RESULTS[0]} -type d -name t_\* -printf "%P ")

debug "RUNHOST = '${RUNHOST}'"
debug "OUTFILE = '${OUTFILE}'"
debug "DIRS    = '${RESULTS[*]}'"
debug "TESTS   = '${TESTS}'"

#creating GNUPLOT file
plotfile=$(mktemp -p .)
info "creating GNUPLOT script in ${plotfile}"

echo "set terminal pdfcairo size 8, 5 font 'Arial,12' noenhanced

set xrange [0:*]
set xtics border nomirror
unset x2tics
set xlabel 'Throughput [tps]'

set logscale y 2
set mytics 4
set ytics border nomirror
unset y2tics
set ylabel 'avg Latency [ms]'

set key left top
unset linetype cycle
set colorsequence ${COLORS:-default}
" >> $plotfile

if [[ ${GRID} ]]
then
    echo "set grid ytics mytics linecolor rgb '#000000' linewidth 1 linetype 0"
    echo "set grid xtics linecolor rgb '#000000' linewidth 1 linetype 0"
    echo
fi >> $plotfile

for i in $(seq ${#RESULTS[@]})
do
    echo "set style line $i linewidth 2 pointtype 6" >> $plotfile
done
echo >> $plotfile

echo "set output '${OUTFILE}'" >> $plotfile
echo >> $plotfile

echo "do for [test in '${TESTS[*]}'] {
  set title sprintf('%s (@${RUNHOST})', test) font ',14'
  plot \\" >> $plotfile

i=0
for RES in ${RESULTS[*]}
do
    i=$(($i + 1))
    commit=$(grep '^ABBRV_COMMIT:' ${RES}/commit_info.yaml | sed 's/^ABBRV_COMMIT: //')
    stamp=$(grep '^TIMESTAMP:' ${RES}/commit_info.yaml | sed 's/^TIMESTAMP: //')
    date=$(date --date=@${stamp} --utc '+%Y-%m-%d %H:%M:%S UTC')
    release=$(grep '^RELEASE:' ${RES}/desc.yaml | sed 's/^RELEASE: //')
    tag=$(grep '^TAG:' ${RES}/desc.yaml | sed 's/^TAG: //')
    if [[ -n ${tag} && ${PREFER_TAG} == 1 ]]
    then
        title=$tag
    elif [[ -n ${release} ]]
    then
        title="${release}, ${date}"
    else
        title="${commit}, ${date}"
    fi
    echo "    sprintf('${RES}/%s/summary.log', test) using 2:4 with linespoints linestyle ${i} title '${title}',\\" >> $plotfile
    echo "    '' index 0 using 2:4:1 with labels center offset 1.5, 0.5 notitle,\\" >> $plotfile
done
echo >> $plotfile

echo "}" >> $plotfile

#creating plot
gnuplot ${plotfile}

if [[ ${KEEP} ]]
then
    mv ${plotfile} ${OUTFILE%.pdf}.gnuplot
else
    rm ${plotfile}
fi

