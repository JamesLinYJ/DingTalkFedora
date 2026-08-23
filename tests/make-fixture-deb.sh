#!/usr/bin/bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

output=${1:?Usage: tests/make-fixture-deb.sh OUTPUT.deb}
output=$(realpath -m -- "${output}")
work_dir=$(mktemp -d /var/tmp/dingtalk-fedora-fixture.XXXXXX)
cleanup() {
    case "${work_dir}" in
        /var/tmp/dingtalk-fedora-fixture.*) rm -rf -- "${work_dir}" ;;
    esac
}
trap cleanup EXIT

control_dir=${work_dir}/control
data_dir=${work_dir}/data
app_root=${data_dir}/opt/apps/com.alibabainc.dingtalk
app_dir=${app_root}/files/1.2.3-Release.1
mkdir -p -- "${control_dir}" "${app_dir}/plugins/dtwebview" \
    "${app_root}/entries/applications" "$(dirname -- "${output}")"

cat >"${control_dir}/control" <<'EOF'
Package: com.alibabainc.dingtalk
Version: 1.2.3-1
Architecture: amd64
Maintainer: Test Fixture <nobody@example.invalid>
Description: Non-proprietary DingTalk-shaped test fixture
EOF

printf '2.0\n' >"${work_dir}/debian-binary"
printf '1.2.3-Release.1\n' >"${app_root}/files/version"
printf '{"appid":"com.alibabainc.dingtalk","version":"1.2.3"}\n' >"${app_root}/info"

cat >"${app_root}/files/Elevator.sh" <<'EOF'
#!/usr/bin/bash
exec "$(dirname -- "$0")/1.2.3-Release.1/com.alibabainc.dingtalk" "$@"
EOF
cat >"${app_dir}/com.alibabainc.dingtalk" <<'EOF'
#!/usr/bin/bash
exit 0
EOF
cat >"${app_root}/entries/applications/com.alibabainc.dingtalk.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=DingTalk Fixture
Exec=/opt/apps/com.alibabainc.dingtalk/files/Elevator.sh %u
Icon=/opt/apps/com.alibabainc.dingtalk/files/logo.ico
Categories=Chat;Office;
MimeType=x-scheme-handler/dingtalk;
EOF
printf 'fixture\n' >"${app_root}/files/logo.ico"
printf '#!/usr/bin/bash\nexit 0\n' >"${app_dir}/plugins/dtwebview/chrome-sandbox"
printf 'fixture\n' >"${app_dir}/libcurl.so.4"
chmod 0755 "${app_root}/files/Elevator.sh" "${app_dir}/com.alibabainc.dingtalk" \
    "${app_dir}/plugins/dtwebview/chrome-sandbox"

tar -C "${control_dir}" -czf "${work_dir}/control.tar.gz" .
tar -C "${data_dir}" -czf "${work_dir}/data.tar.gz" .
(
    cd "${work_dir}"
    ar r "${output}" debian-binary control.tar.gz data.tar.gz >/dev/null
)
printf '%s\n' "${output}"
