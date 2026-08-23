#!/usr/bin/bash

project_root() {
    cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P
}
info() {
    printf '[dingtalk-fedora] %s\n' "$*"
}

warn() {
    printf '[dingtalk-fedora] WARNING: %s\n' "$*" >&2
}

die() {
    printf '[dingtalk-fedora] ERROR: %s\n' "$*" >&2
    exit 1
}

require_command() {
    command -v "$1" >/dev/null 2>&1 || die "Missing command: $1"
}

rpm_safe_version() {
    local value=$1
    value=${value#*:}
    value=${value//-/.}
    value=$(sed 's/[^A-Za-z0-9._+~]/./g' <<<"${value}")
    [[ ${value} =~ ^[A-Za-z0-9] ]] || value="0.${value}"
    printf '%s\n' "${value}"
}

map_deb_arch() {
    case "$1" in
        amd64) printf 'x86_64\n' ;;
        arm64) printf 'aarch64\n' ;;
        *) return 1 ;;
    esac
}

host_rpm_arch() {
    rpm --eval '%{_arch}'
}

assert_redhat_family() {
    local distro_id distro_like
    # shellcheck disable=SC1091
    source /etc/os-release
    distro_id=${ID:-}
    distro_like=${ID_LIKE:-}
    case " ${distro_id} ${distro_like} " in
        *' fedora '*|*' rhel '*|*' centos '*|*' rocky '*|*' almalinux '*|*' ol '*) ;;
        *) die "This installer supports Fedora and RHEL-family distributions, not ${distro_id:-unknown}." ;;
    esac
}

latest_dingtalk_deb() {
    local search_dir=$1
    local candidate candidate_time latest_path='' latest_time=0

    [[ -d ${search_dir} ]] || return 1
    while IFS= read -r -d '' candidate; do
        candidate_time=$(stat -c %Y -- "${candidate}")
        if (( candidate_time > latest_time )); then
            latest_time=${candidate_time}
            latest_path=${candidate}
        fi
    done < <(
        find "${search_dir}" -maxdepth 2 -type f \
            \( -iname '*dingtalk*.deb' -o -iname 'com.alibabainc.dingtalk*.deb' \) \
            -print0 2>/dev/null
    )

    [[ -n ${latest_path} ]] || return 1
    printf '%s\n' "${latest_path}"
}

download_verified() {
    local url=$1
    local expected_sha256=$2
    local destination=$3
    local actual_sha256

    if [[ -f ${destination} ]]; then
        actual_sha256=$(sha256sum "${destination}" | awk '{print $1}')
        if [[ ${actual_sha256} == "${expected_sha256}" ]]; then
            info "Using cached $(basename -- "${destination}")"
            return 0
        fi
        warn "Discarding a cache entry with the wrong SHA-256: ${destination}"
        unlink "${destination}"
    fi

    mkdir -p -- "$(dirname -- "${destination}")"
    info "Downloading ${url}"
    curl --fail --location --retry 4 --retry-all-errors \
        --output "${destination}.part" "${url}"
    actual_sha256=$(sha256sum "${destination}.part" | awk '{print $1}')
    [[ ${actual_sha256} == "${expected_sha256}" ]] || {
        unlink "${destination}.part"
        die "SHA-256 mismatch for ${url}"
    }
    mv -- "${destination}.part" "${destination}"
}

offline_queue_count() {
    local queue_dir=/var/lib/dnf/offline/packages
    if [[ -d ${queue_dir} ]]; then
        find "${queue_dir}" -maxdepth 1 -type f -print 2>/dev/null | wc -l
    else
        printf '0\n'
    fi
}
