#!/usr/bin/bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
# shellcheck source=../scripts/lib/common.sh
source "${root}/scripts/lib/common.sh"

[[ $(rpm_safe_version '1:8.1.0-2') == 8.1.0.2 ]]
[[ $(map_deb_arch amd64) == x86_64 ]]
[[ $(map_deb_arch arm64) == aarch64 ]]
if map_deb_arch mips64el >/dev/null 2>&1; then
    die "Unsupported architecture unexpectedly succeeded."
fi

test_dir=$(mktemp -d /var/tmp/dingtalk-fedora-tests.XXXXXX)
cleanup() {
    case "${test_dir}" in
        /var/tmp/dingtalk-fedora-tests.*) rm -rf -- "${test_dir}" ;;
    esac
}
trap cleanup EXIT

fixture_deb=${test_dir}/com.alibabainc.dingtalk_1.2.3-1_amd64.deb
output_dir=${test_dir}/rpms
result_file=${test_dir}/result
"${root}/tests/make-fixture-deb.sh" "${fixture_deb}" >/dev/null
DINGTALK_FEDORA_RESULT_FILE=${result_file} \
    "${root}/scripts/build-dingtalk-rpm.sh" "${fixture_deb}" "${output_dir}"

mapfile -d '' -t result_rpms <"${result_file}"
[[ ${#result_rpms[@]} -eq 1 ]]
fixture_rpm=${result_rpms[0]}
[[ -n ${fixture_rpm} ]]
[[ $(rpm -qp --qf '%{VERSION}' "${fixture_rpm}") == 1.2.3.1 ]]
rpm -qp --requires "${fixture_rpm}" | grep -Fx dingtalk-private-openldap24 >/dev/null
rpm -qp --requires "${fixture_rpm}" | grep -Fx dingtalk-private-pangox >/dev/null
rpm -qlp "${fixture_rpm}" | grep -Fx /usr/bin/dingtalk >/dev/null
rpm -qlp "${fixture_rpm}" | grep -Fx /usr/share/applications/com.alibabainc.dingtalk.desktop >/dev/null

extract_dir=${test_dir}/extract
mkdir -p -- "${extract_dir}"
(
    cd "${extract_dir}"
    rpm2cpio "${fixture_rpm}" | cpio -idm --quiet
)
grep -Fx 'Exec=/usr/bin/dingtalk %u' \
    "${extract_dir}/usr/share/applications/com.alibabainc.dingtalk.desktop" >/dev/null
bash -n "${extract_dir}/usr/bin/dingtalk"

malicious_tar=${test_dir}/malicious.tar
python3 - "${malicious_tar}" <<'PY'
import io
import sys
import tarfile

with tarfile.open(sys.argv[1], "w") as archive:
    payload = b"blocked\n"
    item = tarfile.TarInfo("../escape")
    item.size = len(payload)
    archive.addfile(item, io.BytesIO(payload))
PY
if "${root}/scripts/safe-extract-tar.py" "${test_dir}/unsafe" \
    <"${malicious_tar}" >/dev/null 2>&1; then
    die "Unsafe tar traversal was not rejected."
fi

malicious_link_tar=${test_dir}/malicious-link.tar
python3 - "${malicious_link_tar}" <<'PY'
import io
import sys
import tarfile

with tarfile.open(sys.argv[1], "w") as archive:
    link = tarfile.TarInfo("opt/apps/com.alibabainc.dingtalk/escape")
    link.type = tarfile.SYMTYPE
    link.linkname = "../../../../outside"
    archive.addfile(link)

    payload = b"blocked\n"
    item = tarfile.TarInfo("opt/apps/com.alibabainc.dingtalk/escape/file")
    item.size = len(payload)
    archive.addfile(item, io.BytesIO(payload))
PY
if "${root}/scripts/safe-extract-tar.py" "${test_dir}/unsafe-link" \
    --prefix opt/apps/com.alibabainc.dingtalk \
    <"${malicious_link_tar}" >/dev/null 2>&1; then
    die "Unsafe tar symlink was not rejected."
fi

info "All tests passed."
