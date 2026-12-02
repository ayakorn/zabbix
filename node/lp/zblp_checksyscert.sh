#!/bin/bash

# crontab user lesspaper
# 5 1 * * * /home/lesspaper/zabbix/lp/zblp_checksyscert.sh -z 10.130.118.72 -h lesspaper2 -s /home/lesspaper/zabbix -e http://localhost:5080/admin > /dev/null 2>&1

export zbhost=__NO__
export zbserver=__NO__
export zbhome=~/zabbix
export rahost=__NO__
export verbose=0

while getopts "h:z:s:e:v" opt; do
    case "$opt" in
    z)  export zbserver=$OPTARG
        ;;
    h)  export zbhost=$OPTARG
        ;;
    e)  export rahost=$OPTARG
        ;;
    s)  export zbhome=$OPTARG
        ;;
    v)  export verbose=1
        ;;
    esac
done

# กำหนดเกณฑ์แจ้งเตือน (12 วัน)
warning_days=12
current_epoch=$(date +%s)
threshold_epoch=$(( current_epoch + (warning_days * 86400) ))

status_dat=/var/tmp/zblp_checksyscert.dat
status_log=/var/tmp/zblp_checksyscert.log
status_all_log=/var/tmp/zblp_checksyscertall.log
> $status_log
> $status_all_log

SKIP_SERIAL="7E1AA9AA11E69D67 32A78E407D402032"

curl -k -s $rahost/status/viewAllSystemCert > $status_dat

jq -r '
  [.. | objects | select(has("serialNumber") or has("subjectDN") or has("notAfter"))] 
  | .[] | [
      (.serialNumber // "N/A"),
      (.subjectDN // "N/A"),
      (.notAfter // "N/A")
    ] | @tsv

' "$status_dat" | while IFS=$'\t' read -r serial subject enddate_str; do
    if [ "$enddate_str" != "N/A" ]; then
        exp_epoch=$(date -d "$enddate_str" +%s 2>/dev/null)
        current_epoch=$(date +%s)
        days_left=$(( (exp_epoch - current_epoch) / 86400 ))
        echo "$subject ($serial) will expire in $days_left days" >> $status_all_log
        if [ "$exp_epoch" -le "$threshold_epoch" ]; then
            echo "$subject ($serial) will expire in $days_left days" >> $status_log
        fi
    fi
done

status_msg=$(cat $status_log | sort | uniq | tr '\n' ';')
if [ $verbose -eq 1 ]
then
    cat $status_log | sort | uniq
else
    $zbhome/bin/zabbix_sender -z $zbserver -s $zbhost -k syscert.info -o "$status_msg"
fi

