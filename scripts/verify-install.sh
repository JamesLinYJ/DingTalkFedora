#!/usr/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib/common.sh
source "${script_dir}/lib/common.sh"

readonly app_files=/opt/apps/com.alibabainc.dingtalk/files
readonly compat_libdir=/usr/lib64/dingtalk-compat
readonly desktop_file=/usr/share/applications/com.alibabainc.dingtalk.desktop

rpm -q com.alibabainc.dingtalk dingtalk-private-openldap24 dingtalk-private-pangox >/dev/null
[[ -x /usr/bin/dingtalk && -r ${app_files}/version ]] || die "DingTalk launcher files are missing."

version_dir=$(tr -d '\r\n' <"${app_files}/version")
[[ ${version_dir} =~ ^[A-Za-z0-9._+-]+$ ]] || die "Unsafe installed version directory: ${version_dir}"
app_dir=${app_files}/${version_dir}
main_binary=${app_dir}/com.alibabainc.dingtalk
curl_library=${app_dir}/libcurl.so.4
sandbox=${app_dir}/plugins/dtwebview/chrome-sandbox

[[ -x ${main_binary} && -f ${curl_library} ]] || die "The installed DingTalk payload is incomplete."
[[ $(stat -c %a "${sandbox}") == 4755 ]] || die "Chromium sandbox mode is not 4755."
grep -Fx 'Exec=/usr/bin/dingtalk %u' "${desktop_file}" >/dev/null || die "Desktop entry does not use the Fedora wrapper."

readelf --version-info "${compat_libdir}/liblber-2.4.so.2.11.7" | grep OPENLDAP_2.4_2 >/dev/null
readelf --version-info "${compat_libdir}/libldap_r-2.4.so.2.11.7" | grep OPENLDAP_2.4_2 >/dev/null
if readelf -d "${compat_libdir}/libldap_r-2.4.so.2.11.7" | grep -Eq 'RPATH|RUNPATH'; then
    die "Private libldap_r contains an unexpected RPATH/RUNPATH."
fi

verify_dir=$(mktemp -d /var/tmp/dingtalk-fedora-verify.XXXXXX)
cleanup() {
    case "${verify_dir}" in
        /var/tmp/dingtalk-fedora-verify.*) rm -rf -- "${verify_dir}" ;;
    esac
}
trap cleanup EXIT

LD_LIBRARY_PATH="${compat_libdir}" ldd -r "${compat_libdir}/libldap_r-2.4.so.2.11.7" \
    >"${verify_dir}/openldap.txt" 2>&1
LD_LIBRARY_PATH="${compat_libdir}" ldd -r "${compat_libdir}/libpangox-1.0.so.0.0.0" \
    >"${verify_dir}/pangox.txt" 2>&1
LD_LIBRARY_PATH="${compat_libdir}:${app_dir}" ldd -r "${curl_library}" \
    >"${verify_dir}/dingtalk-curl.txt" 2>&1
LD_LIBRARY_PATH="${compat_libdir}:${app_dir}" ldd "${main_binary}" \
    >"${verify_dir}/dingtalk-main.txt" 2>&1

if grep -Eiq 'not found|undefined symbol|no version information|version .* not found' \
    "${verify_dir}"/*.txt; then
    cat "${verify_dir}"/*.txt >&2
    die "Runtime dependency verification failed."
fi

info "RPM packages, OPENLDAP_2.4_2, Pangox, desktop entry and DingTalk ELF dependencies are valid."
