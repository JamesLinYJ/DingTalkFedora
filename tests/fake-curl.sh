#!/usr/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

output=''
write_out=0

while (($#)); do
    case "$1" in
        --output|-o)
            shift
            output=${1:?missing fake curl output path}
            ;;
        --write-out|-w)
            write_out=1
            shift
            : "${1:?missing fake curl write-out format}"
            ;;
    esac
    shift
done

if [[ ${output} == /dev/null ]]; then
    printf 'resolve\n' >>"${DINGTALK_FAKE_CURL_LOG}"
    printf '%s' "${DINGTALK_FAKE_FINAL_URL}"
else
    printf 'download\n' >>"${DINGTALK_FAKE_CURL_LOG}"
    cp -- "${DINGTALK_FAKE_DEB}" "${output:?fake curl received no output path}"
    (( write_out == 0 )) || printf '%s' "${DINGTALK_FAKE_FINAL_URL}"
fi
