#!/usr/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib/common.sh
source "${script_dir}/lib/common.sh"

usage() {
    cat <<'EOF'
Usage: scripts/download-dingtalk-deb.sh [DOWNLOAD_DIRECTORY]

Resolve DingTalk's official Linux redirect for this computer, download the
latest DEB with resume support, and print its local path. Existing verified
downloads are reused.
EOF
}

[[ ${1:-} != '-h' && ${1:-} != '--help' ]] || {
    usage
    exit 0
}
[[ $# -le 1 ]] || {
    usage >&2
    exit 2
}

for command_name in ar basename curl date mkdir mv realpath rpm sha256sum tr unlink; do
    require_command "${command_name}"
done

clean_url() {
    local value=$1
    value=${value//$'\r'/}
    value=${value//$'\n'/}
    printf '%s' "${value}"
}

is_official_download_url() {
    local value=${1,,}
    [[ ${value} =~ ^https://([a-z0-9-]+\.)*dingtalk\.com(:443)?/ ]]
}

download_dir=${1:-${DINGTALK_FEDORA_DOWNLOAD_CACHE:-${XDG_CACHE_HOME:-${HOME}/.cache}/dingtalk-fedora/downloads}}
mkdir -p -- "${download_dir}"
download_dir=$(realpath -- "${download_dir}")

rpm_arch=$(host_rpm_arch)
case "${rpm_arch}" in
    x86_64)
        deb_arch=amd64
        official_endpoint=https://www.dingtalk.com/win/d/qd=linux_amd64
        ;;
    aarch64)
        deb_arch=arm64
        official_endpoint=https://www.dingtalk.com/win/d/qd=linux_arm64
        ;;
    *) die "DingTalk's automatic DEB download is unsupported on ${rpm_arch}." ;;
esac

info "Resolving the latest ${deb_arch} DEB from ${official_endpoint}"
latest_url=$(curl --fail --silent --show-error --location \
    --proto '=https' --proto-redir '=https' \
    --range 0-0 --max-filesize 1048576 --max-time 60 \
    --retry 4 --retry-all-errors \
    --output /dev/null --write-out '%{url_effective}' \
    "${official_endpoint}")
latest_url=$(clean_url "${latest_url}")
is_official_download_url "${latest_url}" || \
    die "The official endpoint redirected outside dingtalk.com: ${latest_url:-missing}"

filename=${latest_url##*/}
filename=${filename%%\?*}
[[ ${filename} =~ ^com\.alibabainc\.dingtalk_[A-Za-z0-9.+:~_-]+_${deb_arch}\.deb$ ]] || \
    die "Unexpected official DingTalk filename: ${filename:-missing}"

destination=${download_dir}/${filename}
partial=${destination}.part
checksum_file=${destination}.sha256

valid_deb_archive() {
    local archive=$1
    local member
    local has_binary=0
    local control_member=''
    local data_member=''

    [[ -s ${archive} ]] || return 1
    while IFS= read -r member; do
        member=${member%$'\r'}
        case "${member}" in
            debian-binary) has_binary=1 ;;
            control.tar.gz|control.tar.xz|control.tar.zst|control.tar.bz2) control_member=${member} ;;
            data.tar.gz|data.tar.xz|data.tar.zst|data.tar.bz2) data_member=${member} ;;
        esac
    done < <(ar t "${archive}" 2>/dev/null)
    (( has_binary == 1 )) && [[ -n ${control_member} && -n ${data_member} ]] || return 1
    [[ $(ar p "${archive}" debian-binary 2>/dev/null | tr -d '\r\n') == 2.0 ]] || return 1

    for member in "${control_member}" "${data_member}"; do
        case "${member}" in
            *.gz)  require_command gzip;  ar p "${archive}" "${member}" 2>/dev/null | gzip -t 2>/dev/null ;;
            *.xz)  require_command xz;    ar p "${archive}" "${member}" 2>/dev/null | xz -t 2>/dev/null ;;
            *.zst) require_command zstd;  ar p "${archive}" "${member}" 2>/dev/null | zstd -q -t 2>/dev/null ;;
            *.bz2) require_command bzip2; ar p "${archive}" "${member}" 2>/dev/null | bzip2 -t 2>/dev/null ;;
            *) return 1 ;;
        esac || return 1
    done
}

checksum_matches() {
    local expected actual ignored

    IFS=' ' read -r expected ignored <"${checksum_file}" || return 1
    [[ ${expected} =~ ^[0-9A-Fa-f]{64}$ ]] || return 1
    actual=$(sha256sum "${destination}")
    actual=${actual%% *}
    [[ ${actual,,} == "${expected,,}" ]]
}

download_to_partial() {
    local resume=$1
    local effective_url
    local -a resume_args=()

    (( resume == 0 )) || resume_args=(--continue-at -)
    effective_url=$(curl --fail --location --show-error \
        --proto '=https' --proto-redir '=https' \
        --retry 8 --retry-all-errors --retry-delay 2 \
        "${resume_args[@]}" --output "${partial}" \
        --write-out '%{url_effective}' "${latest_url}")
    effective_url=$(clean_url "${effective_url}")
    is_official_download_url "${effective_url}" || \
        die "The package download redirected outside dingtalk.com: ${effective_url:-missing}"
}

reuse_cached=0
if [[ -f ${destination} ]]; then
    if [[ -f ${checksum_file} ]] && checksum_matches; then
        reuse_cached=1
    elif [[ -f ${checksum_file} ]]; then
        warn "Cached DEB checksum mismatch; downloading a clean copy."
    elif valid_deb_archive "${destination}"; then
        (cd "${download_dir}" && sha256sum "${filename}" >"$(basename -- "${checksum_file}")")
        reuse_cached=1
    fi
fi

if (( reuse_cached == 1 )); then
    info "Using cached official DEB: ${destination}"
else
    if [[ -e ${destination} ]]; then
        warn "Discarding an invalid cached DEB: ${destination}"
        unlink -- "${destination}"
        unlink -- "${checksum_file}" 2>/dev/null || true
    fi

    if [[ -f ${partial} ]] && valid_deb_archive "${partial}"; then
        info "Recovering an already complete partial download"
    else
        info "Downloading ${filename} (an interrupted .part file will be resumed)"
        download_to_partial 1
        if ! valid_deb_archive "${partial}"; then
            invalid_partial=${partial}.invalid.$(date +%s).$$
            warn "The resumed file failed full archive validation; preserving it at ${invalid_partial} and retrying once."
            mv -- "${partial}" "${invalid_partial}"
            download_to_partial 0
            valid_deb_archive "${partial}" || \
                die "The official download is not a complete Debian package; data was kept at ${partial}."
        fi
    fi
    mv -- "${partial}" "${destination}"
    (cd "${download_dir}" && sha256sum "${filename}" >"$(basename -- "${checksum_file}")")
fi

if [[ -n ${DINGTALK_FEDORA_RESULT_FILE:-} ]]; then
    printf '%s\0' "${destination}" >"${DINGTALK_FEDORA_RESULT_FILE}"
fi

printf 'DEB=%s\n' "${destination}"
