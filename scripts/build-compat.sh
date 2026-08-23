#!/usr/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib/common.sh
source "${script_dir}/lib/common.sh"

root=$(project_root)
output_dir=${1:-${root}/dist}
source_cache=${DINGTALK_FEDORA_SOURCE_CACHE:-${XDG_CACHE_HOME:-${HOME}/.cache}/dingtalk-fedora/sources}
topdir=${root}/.build/compat-rpmbuild

readonly pangox_source=pangox-compat-0.0.2.tar.xz
readonly pangox_url=https://download.gnome.org/sources/pangox-compat/0.0/pangox-compat-0.0.2.tar.xz
readonly pangox_sha256=552092b3b6c23f47f4beee05495d0f9a153781f62a1c4b7ec53857a37dfce046
readonly openldap_source=openldap-2.4.59.tgz
readonly openldap_url=https://www.openldap.org/software/download/OpenLDAP/openldap-release/openldap-2.4.59.tgz
readonly openldap_sha256=99f37d6747d88206c470067eda624d5e48c1011e943ec0ab217bae8712e22f34

for command_name in curl rpmbuild rpm sha256sum; do
    require_command "${command_name}"
done

mkdir -p -- "${output_dir}" "${source_cache}" \
    "${topdir}/BUILD" "${topdir}/BUILDROOT" "${topdir}/RPMS" \
    "${topdir}/SOURCES" "${topdir}/SPECS" "${topdir}/SRPMS"

download_verified "${pangox_url}" "${pangox_sha256}" "${source_cache}/${pangox_source}"
download_verified "${openldap_url}" "${openldap_sha256}" "${source_cache}/${openldap_source}"

install -p -m 0644 "${source_cache}/${pangox_source}" "${topdir}/SOURCES/${pangox_source}"
install -p -m 0644 "${source_cache}/${openldap_source}" "${topdir}/SOURCES/${openldap_source}"
install -p -m 0644 "${root}/packaging/patches/pangox-compat-modern-pango.patch" \
    "${topdir}/SOURCES/pangox-compat-modern-pango.patch"
install -p -m 0644 "${root}/packaging/patches/openldap-debian-symbol-versions.patch" \
    "${topdir}/SOURCES/openldap-debian-symbol-versions.patch"
install -p -m 0644 "${root}/packaging/dingtalk-private-pangox.spec" \
    "${topdir}/SPECS/dingtalk-private-pangox.spec"
install -p -m 0644 "${root}/packaging/dingtalk-private-openldap24.spec" \
    "${topdir}/SPECS/dingtalk-private-openldap24.spec"

info "Building the private Pangox RPM"
rpmbuild -bb --define "_topdir ${topdir}" \
    "${topdir}/SPECS/dingtalk-private-pangox.spec"

info "Building the private OpenLDAP 2.4 RPM"
rpmbuild -bb --define "_topdir ${topdir}" \
    "${topdir}/SPECS/dingtalk-private-openldap24.spec"

arch=$(host_rpm_arch)
pangox_rpm=$(find "${topdir}/RPMS/${arch}" -maxdepth 1 -type f \
    -name 'dingtalk-private-pangox-*.rpm' -print | sort -V | tail -n 1)
openldap_rpm=$(find "${topdir}/RPMS/${arch}" -maxdepth 1 -type f \
    -name 'dingtalk-private-openldap24-*.rpm' -print | sort -V | tail -n 1)

[[ -n ${pangox_rpm} && -n ${openldap_rpm} ]] || die "Compatibility RPM build did not produce both packages."

install -p -m 0644 "${pangox_rpm}" "${output_dir}/"
install -p -m 0644 "${openldap_rpm}" "${output_dir}/"
pangox_rpm="${output_dir}/$(basename -- "${pangox_rpm}")"
openldap_rpm="${output_dir}/$(basename -- "${openldap_rpm}")"

# These newly built local RPMs have no publisher signatures. Check their
# embedded digests here; installation later honors the host DNF policy.
rpm --nosignature -K "${pangox_rpm}" "${openldap_rpm}" >/dev/null
rpm -qp --provides "${pangox_rpm}" | grep -F 'libpangox-1.0.so.0()(64bit)' >/dev/null
rpm -qp --provides "${openldap_rpm}" | grep -F 'liblber-2.4.so.2(OPENLDAP_2.4_2)(64bit)' >/dev/null
rpm -qp --provides "${openldap_rpm}" | grep -F 'libldap-2.4.so.2()(64bit)' >/dev/null
rpm -qp --provides "${openldap_rpm}" | grep -F 'libldap_r-2.4.so.2(OPENLDAP_2.4_2)(64bit)' >/dev/null

if [[ -n ${DINGTALK_FEDORA_RESULT_FILE:-} ]]; then
    printf '%s\0%s\0' "${pangox_rpm}" "${openldap_rpm}" \
        >"${DINGTALK_FEDORA_RESULT_FILE}"
fi

printf 'RPM=%s\n' "${pangox_rpm}"
printf 'RPM=%s\n' "${openldap_rpm}"
