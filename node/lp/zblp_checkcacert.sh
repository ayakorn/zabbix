#!/bin/bash

# crontab user lesspaper
# 5 1 * * * /home/lesspaper/zabbix/lp/zblp_checkcacert.sh -z 10.130.118.72 -h lesspaper2 -s /home/lesspaper/zabbix -e https://10.130.96.215:5442 > /dev/null 2>&1

export zbhost=__NO__
export zbserver=__NO__
export zbhome=~/zabbix
export ejbcahost=__NO__
export verbose=0

while getopts "h:z:s:e:v" opt; do
    case "$opt" in
    z)  export zbserver=$OPTARG
        ;;
    h)  export zbhost=$OPTARG
        ;;
    e)  export ejbcahost=$OPTARG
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

status_dat=/var/tmp/zblp_checkcacert.dat
status_log=/var/tmp/zblp_checkcacert.log
status_all_log=/var/tmp/zblp_checkcacertall.log
> $status_log
> $status_all_log

SKIP_SERIAL="7E1AA9AA11E69D67 32A78E407D402032"

#curl -k -s https://10.130.96.215:5442/ejbca/retrieve/ca_certs.jsp > $status_dat
curl -k -s $ejbcahost/ejbca/retrieve/ca_certs.jsp > $status_dat

for line in $(cat $status_dat | grep -oP '<a\s+href="\K[^"]+(?=">Download PEM chain</a>)'); do
    line=$(echo $line | grep -o 'webdist/.*')
#    url="https://10.130.96.215:5442/ejbca/publicweb/$line"
    url="$ejbcahost/ejbca/publicweb/$line"
    curl -k -s "$url" | awk '/-----BEGIN CERTIFICATE-----/{flag=1} flag; /-----END CERTIFICATE-----/{flag=0; print "---END_CERT---"}' | while IFS= read -r line; do
        cert_block+="$line\n"

        if [[ "$line" == "---END_CERT---" ]]; then
            serial=$(echo -e "$cert_block" | openssl x509 -noout -serial | cut -d= -f2)
            subject=$(echo -e "$cert_block" | openssl x509 -noout -subject | sed 's/subject=//')
            enddate_str=$(echo -e "$cert_block" | openssl x509 -noout -enddate | cut -d= -f2)

            # ตรวจสอบว่าต้องข้ามไหม
            if [[ " $SKIP_SERIAL " =~ " $serial " ]]; then
                cert_block=""
                continue
            fi

            # แปลงวันที่เป็น Epoch
            if date -d "$enddate_str" >/dev/null 2>&1; then
                exp_epoch=$(date -d "$enddate_str" +%s)
            else
                exp_epoch=$(date -j -f "%b %d %T %Y %Z" "$enddate_str" +%s)
            fi

            days_left=$(( (exp_epoch - current_epoch) / 86400 ))

            echo "$subject ($serial) will expire in $days_left days" >> $status_all_log
            # ตรวจสอบใกล้หมดอายุ
            if [ "$exp_epoch" -le "$threshold_epoch" ]; then
                echo "$subject ($serial) will expire in $days_left days" >> $status_log
            fi

            cert_block=""
        fi
    done
done

status_msg=$(cat $status_log | sort | uniq | tr '\n' ';')
if [ $verbose -eq 1 ]
then
    cat $status_log | sort | uniq
else
    $zbhome/bin/zabbix_sender -z $zbserver -s $zbhost -k cacert.info -o "$status_msg"
fi

