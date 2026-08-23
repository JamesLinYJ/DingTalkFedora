#!/usr/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=lib/common.sh
source "${script_dir}/lib/common.sh"

usage() {
    cat <<'EOF'
Usage: scripts/build-dingtalk-rpm.sh DINGTALK.deb [OUTPUT_DIRECTORY]

Converts an official DingTalk DEB into a local RPM without executing any
Debian maintainer scripts. The input DEB is never copied into the repository.
EOF
}

[[ ${1:-} != '-h' && ${1:-} != '--help' ]] || {
    usage
    exit 0
}
[[ $# -ge 1 && $# -le 2 ]] || {
    usage >&2
    exit 2
}

root=$(project_root)
deb_file=$(realpath -- "$1")
output_dir=$(realpath -m -- "${2:-${root}/dist}")
[[ -f ${deb_file} ]] || die "DEB file not found: ${deb_file}"

for command_name in ar awk df find install python3 realpath rpm rpmbuild sed sha256sum tar; do
    require_command "${command_name}"
done

deb_size=$(stat -c %s -- "${deb_file}")
available_kib=$(df -Pk /var/tmp | awk 'NR == 2 {print $4}')
required_kib=$((deb_size * 3 / 1024 + 524288))
(( available_kib >= required_kib )) || \
    die "Not enough free space in /var/tmp (need about $((required_kib / 1024)) MiB)."

work_dir=$(mktemp -d /var/tmp/dingtalk-fedora-convert.XXXXXX)
cleanup() {
    if [[ ${DINGTALK_FEDORA_KEEP_WORK:-0} == 1 ]]; then
        warn "Keeping conversion workspace: ${work_dir}"
        return
    fi
    case "${work_dir}" in
        /var/tmp/dingtalk-fedora-convert.*) rm -rf -- "${work_dir}" ;;
        *) warn "Refusing to remove unexpected workspace: ${work_dir}" ;;
    esac
}
trap cleanup EXIT

control_dir=${work_dir}/control
payload_dir=${work_dir}/payload
topdir=${work_dir}/rpmbuild
mkdir -p -- "${control_dir}" "${payload_dir}" "${output_dir}" \
    "${topdir}/BUILD" "${topdir}/BUILDROOT" "${topdir}/RPMS" \
    "${topdir}/SOURCES" "${topdir}/SPECS" "${topdir}/SRPMS"

mapfile -t ar_members < <(ar t "${deb_file}" | sed 's/[[:space:]]*$//')
control_member=$(printf '%s\n' "${ar_members[@]}" | grep -E '^control\.tar\.(gz|xz|zst|bz2)$' | head -n 1 || true)
data_member=$(printf '%s\n' "${ar_members[@]}" | grep -E '^data\.tar\.(gz|xz|zst|bz2)$' | head -n 1 || true)
[[ -n ${control_member} && -n ${data_member} ]] || die "The file is not a supported Debian binary package."

extract_member() {
    local member=$1
    local destination=$2
    local prefix=${3:-}
    local extractor_args=("${destination}")
    [[ -z ${prefix} ]] || extractor_args+=(--prefix "${prefix}")

    case "${member}" in
        *.gz)  require_command gzip;  ar p "${deb_file}" "${member}" | gzip -dc ;;
        *.xz)  require_command xz;    ar p "${deb_file}" "${member}" | xz -dc ;;
        *.zst) require_command zstd;  ar p "${deb_file}" "${member}" | zstd -dc ;;
        *.bz2) require_command bzip2; ar p "${deb_file}" "${member}" | bzip2 -dc ;;
        *) die "Unsupported tar compression: ${member}" ;;
    esac | "${script_dir}/safe-extract-tar.py" "${extractor_args[@]}"
}

info "Reading Debian control metadata"
extract_member "${control_member}" "${control_dir}"
control_file=$(find "${control_dir}" -maxdepth 2 -type f -name control -print -quit)
[[ -n ${control_file} ]] || die "The DEB has no control file."

deb_package=$(awk -F': *' '$1 == "Package" {print $2; exit}' "${control_file}" | tr -d '\r')
deb_version=$(awk -F': *' '$1 == "Version" {print $2; exit}' "${control_file}" | tr -d '\r')
deb_arch=$(awk -F': *' '$1 == "Architecture" {print $2; exit}' "${control_file}" | tr -d '\r')
[[ ${deb_package} == com.alibabainc.dingtalk ]] || die "Unexpected DEB package name: ${deb_package:-missing}"
[[ -n ${deb_version} && -n ${deb_arch} ]] || die "Incomplete Debian control metadata."

rpm_arch=$(map_deb_arch "${deb_arch}") || die "Unsupported DingTalk architecture: ${deb_arch}"
[[ ${rpm_arch} == "$(host_rpm_arch)" ]] || \
    die "The ${deb_arch} DEB does not match this $(host_rpm_arch) computer."
rpm_version=$(rpm_safe_version "${deb_version}")

info "Securely extracting the DingTalk payload"
extract_member "${data_member}" "${payload_dir}" 'opt/apps/com.alibabainc.dingtalk'

app_root=${payload_dir}/opt/apps/com.alibabainc.dingtalk
version_file=${app_root}/files/version
[[ -r ${version_file} ]] || die "DingTalk payload has no files/version file."
version_dir=$(tr -d '\r\n' <"${version_file}")
[[ ${version_dir} =~ ^[A-Za-z0-9._+-]+$ ]] || die "Unsafe DingTalk version directory: ${version_dir}"
app_dir=${app_root}/files/${version_dir}
[[ -x ${app_dir}/com.alibabainc.dingtalk && -x ${app_root}/files/Elevator.sh ]] || \
    die "DingTalk payload is missing its launcher or main executable."

# Prefer the host's current graphics/C++ runtime on modern Red Hat systems.
find "${app_dir}" -maxdepth 1 \
    \( -name 'libm.so.6' -o -name 'libgbm.so*' -o -name 'libGLX.so*' \
       -o -name 'libGLdispatch.so*' -o -name 'libffi.so.6*' \
       -o -name 'libstdc++.so.6*' \) -delete

install -D -p -m 0755 "${root}/packaging/files/dingtalk-wrapper" \
    "${payload_dir}/usr/bin/dingtalk"
desktop_source=${app_root}/entries/applications/com.alibabainc.dingtalk.desktop
[[ -f ${desktop_source} ]] || die "DingTalk payload has no desktop entry."
install -D -p -m 0644 "${desktop_source}" \
    "${payload_dir}/usr/share/applications/com.alibabainc.dingtalk.desktop"
sed -i 's@^Exec=.*@Exec=/usr/bin/dingtalk %u@' \
    "${payload_dir}/usr/share/applications/com.alibabainc.dingtalk.desktop"
if command -v desktop-file-validate >/dev/null 2>&1; then
    desktop-file-validate "${payload_dir}/usr/share/applications/com.alibabainc.dingtalk.desktop"
fi

chmod 4755 "${app_dir}/plugins/dtwebview/chrome-sandbox"

spec_file=${topdir}/SPECS/com.alibabainc.dingtalk.spec
cat >"${spec_file}" <<EOF
Name:           com.alibabainc.dingtalk
Version:        ${rpm_version}
Release:        100.dingtalkfedora%{?dist}
Summary:        DingTalk Linux client repackaged for Fedora and RHEL

License:        LicenseRef-DingTalk-Proprietary
URL:            https://www.dingtalk.com/download
BuildArch:      ${rpm_arch}

Requires:       dingtalk-private-openldap24
Requires:       dingtalk-private-pangox
Provides:       dingtalk = %{version}-%{release}

%description
The official, proprietary DingTalk Linux client converted locally from a
downloaded or explicitly supplied Debian package. This RPM is not distributed
by this project.

%prep

%build

%install
install -d -m 0755 %{buildroot}
cp -a '${payload_dir}/.' %{buildroot}/
test -x %{buildroot}/opt/apps/com.alibabainc.dingtalk/files/${version_dir}/com.alibabainc.dingtalk
test -x %{buildroot}/usr/bin/dingtalk
test "\$(stat -c %a %{buildroot}/opt/apps/com.alibabainc.dingtalk/files/${version_dir}/plugins/dtwebview/chrome-sandbox)" = 4755

%files
%defattr(-,root,root,-)
/opt/apps/com.alibabainc.dingtalk
/usr/bin/dingtalk
/usr/share/applications/com.alibabainc.dingtalk.desktop

%changelog
* Sun Aug 23 2026 DingTalk Fedora contributors - ${rpm_version}-100.dingtalkfedora
- Convert the user-supplied official DEB without running Debian scriptlets.
EOF

info "Building com.alibabainc.dingtalk ${rpm_version} for ${rpm_arch}"
rpmbuild -bb --define "_topdir ${topdir}" "${spec_file}"

built_rpm=$(find "${topdir}/RPMS/${rpm_arch}" -maxdepth 1 -type f \
    -name 'com.alibabainc.dingtalk-*.rpm' -print | sort -V | tail -n 1)
[[ -n ${built_rpm} ]] || die "DingTalk RPM build produced no package."
install -p -m 0644 "${built_rpm}" "${output_dir}/"
output_rpm=${output_dir}/$(basename -- "${built_rpm}")

# This newly built local RPM has no publisher signature. Check its embedded
# header/payload digests here; installation later honors the host DNF policy.
rpm --nosignature -K "${output_rpm}" >/dev/null
rpm -qp --requires "${output_rpm}" | grep -Fx dingtalk-private-openldap24 >/dev/null
rpm -qp --requires "${output_rpm}" | grep -Fx dingtalk-private-pangox >/dev/null
sha256sum "${output_rpm}" >"${output_rpm}.sha256"

if [[ -n ${DINGTALK_FEDORA_RESULT_FILE:-} ]]; then
    printf '%s\0' "${output_rpm}" >"${DINGTALK_FEDORA_RESULT_FILE}"
fi

printf 'RPM=%s\n' "${output_rpm}"
