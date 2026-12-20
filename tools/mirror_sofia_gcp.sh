#!/bin/bash
#
# (w) Axel XL Schwenke <axel@mariadb.com>
#
# $Id$

set -e

cd /mnt/bigdisk/export

{
    date -u "+---- %c ----"
    gcloud storage rsync regressiontest-results/ gs://xl-transfer-bucket/regressiontest-results/ \
      --recursive --delete-unmatched-destination-objects
    gcloud storage rsync regressiontest-xfer/ gs://xl-transfer-bucket/regressiontest-xfer/ \
      --recursive --delete-unmatched-destination-objects
    echo "---- end ----"
} 2>&1 > /var/log/mirror/mirror_to_gcp.log

