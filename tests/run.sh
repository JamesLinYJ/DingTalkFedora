#!/usr/bin/bash
# SPDX-License-Identifier: Apache-2.0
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

fake_bin=${test_dir}/fake-bin
download_dir=${test_dir}/downloads
download_result=${test_dir}/download-result
fake_curl_log=${test_dir}/fake-curl.log
fake_final_url=https://dtapp-pub.dingtalk.com/dingtalk-desktop/xc_dingtalk_update/linux_deb/Release/com.alibabainc.dingtalk_1.2.3_amd64.deb
mkdir -p -- "${fake_bin}"
install -p -m 0755 "${root}/tests/fake-curl.sh" "${fake_bin}/curl"

PATH="${fake_bin}:${PATH}" \
    DINGTALK_FAKE_DEB=${fixture_deb} \
    DINGTALK_FAKE_FINAL_URL=${fake_final_url} \
    DINGTALK_FAKE_CURL_LOG=${fake_curl_log} \
    DINGTALK_FEDORA_RESULT_FILE=${download_result} \
    "${root}/scripts/download-dingtalk-deb.sh" "${download_dir}"
mapfile -d '' -t downloaded_debs <"${download_result}"
[[ ${#downloaded_debs[@]} -eq 1 ]]
cmp -- "${fixture_deb}" "${downloaded_debs[0]}"
(cd "${download_dir}" && sha256sum -c -- *.sha256 >/dev/null)

# Resolving the official endpoint happens on every run, but an unchanged,
# verified version must be reused without a second 400+ MiB transfer.
PATH="${fake_bin}:${PATH}" \
    DINGTALK_FAKE_DEB=${fixture_deb} \
    DINGTALK_FAKE_FINAL_URL=${fake_final_url} \
    DINGTALK_FAKE_CURL_LOG=${fake_curl_log} \
    DINGTALK_FEDORA_RESULT_FILE=${download_result} \
    "${root}/scripts/download-dingtalk-deb.sh" "${download_dir}"
[[ $(grep -c '^resolve$' "${fake_curl_log}") == 2 ]]
[[ $(grep -c '^download$' "${fake_curl_log}") == 1 ]]

# A changed cache file must fail its recorded SHA-256 and be replaced from the
# official URL instead of being converted.
printf 'corrupt-cache\n' >>"${downloaded_debs[0]}"
PATH="${fake_bin}:${PATH}" \
    DINGTALK_FAKE_DEB=${fixture_deb} \
    DINGTALK_FAKE_FINAL_URL=${fake_final_url} \
    DINGTALK_FAKE_CURL_LOG=${fake_curl_log} \
    DINGTALK_FEDORA_RESULT_FILE=${download_result} \
    "${root}/scripts/download-dingtalk-deb.sh" "${download_dir}"
cmp -- "${fixture_deb}" "${downloaded_debs[0]}"
[[ $(grep -c '^resolve$' "${fake_curl_log}") == 3 ]]
[[ $(grep -c '^download$' "${fake_curl_log}") == 2 ]]

# A path which merely contains "dingtalk.com" must not pass the hostname
# boundary check.
outside_log=${test_dir}/outside-curl.log
if PATH="${fake_bin}:${PATH}" \
    DINGTALK_FAKE_DEB=${fixture_deb} \
    DINGTALK_FAKE_FINAL_URL=https://example.invalid/pretend.dingtalk.com/com.alibabainc.dingtalk_1.2.3_amd64.deb \
    DINGTALK_FAKE_CURL_LOG=${outside_log} \
    "${root}/scripts/download-dingtalk-deb.sh" "${test_dir}/outside-download" \
    >/dev/null 2>&1; then
    die "A non-DingTalk download host was unexpectedly accepted."
fi
[[ $(grep -c '^resolve$' "${outside_log}") == 1 ]]
[[ $(grep -c '^download$' "${outside_log}" || true) == 0 ]]

# GNU ar can list some truncated archives. Ensure the downloader tests the
# complete compressed control/data streams and rejects one even after retry.
truncated_deb=${test_dir}/com.alibabainc.dingtalk_1.2.4_amd64.deb
cp -- "${fixture_deb}" "${truncated_deb}"
truncate -s -20 "${truncated_deb}"
truncated_log=${test_dir}/truncated-curl.log
if PATH="${fake_bin}:${PATH}" \
    DINGTALK_FAKE_DEB=${truncated_deb} \
    DINGTALK_FAKE_FINAL_URL=https://dtapp-pub.dingtalk.com/com.alibabainc.dingtalk_1.2.4_amd64.deb \
    DINGTALK_FAKE_CURL_LOG=${truncated_log} \
    "${root}/scripts/download-dingtalk-deb.sh" "${test_dir}/truncated-download" \
    >/dev/null 2>&1; then
    die "A truncated DingTalk DEB was unexpectedly accepted."
fi
[[ $(grep -c '^download$' "${truncated_log}") == 2 ]]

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
