#!/usr/bin/bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=scripts/lib/common.sh
source "${script_dir}/scripts/lib/common.sh"

usage() {
    cat <<'EOF'
Usage: ./install.sh [OPTIONS] [DINGTALK.deb]

Build and install the official DingTalk DEB on Fedora or a RHEL-family system.
If DINGTALK.deb is omitted, the latest matching package is downloaded directly
from DingTalk's official architecture-specific endpoint.

Options:
  --build-only       Build the RPMs but do not install them
  --launch           Start DingTalk after a successful installation
  --keep-work        Keep the temporary DEB conversion directory
  --no-deps          Do not install missing build dependencies
  --output DIR       Place generated RPMs in DIR (default: ./dist)
  -h, --help         Show this help
EOF
}

build_only=0
launch_after=0
keep_work=0
bootstrap_deps=1
output_dir=${script_dir}/dist
deb_file=''

while (($#)); do
    case "$1" in
        --build-only) build_only=1 ;;
        --launch) launch_after=1 ;;
        --keep-work) keep_work=1 ;;
        --no-deps) bootstrap_deps=0 ;;
        --output)
            shift
            [[ $# -gt 0 ]] || die "--output requires a directory."
            output_dir=$1
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --) shift; break ;;
        -*) die "Unknown option: $1" ;;
        *)
            [[ -z ${deb_file} ]] || die "Only one DEB file can be installed at a time."
            deb_file=$1
            ;;
    esac
    shift
done

if (($#)); then
    [[ -z ${deb_file} && $# -eq 1 ]] || die "Only one DEB file can be installed at a time."
    deb_file=$1
fi

(( EUID != 0 )) || die "Run ./install.sh as your normal user; it invokes sudo only when needed."
assert_redhat_family

mkdir -p -- "${output_dir}"
output_dir=$(realpath -- "${output_dir}")
result_dir=$(mktemp -d /var/tmp/dingtalk-fedora-results.XXXXXX)
cleanup_results() {
    case "${result_dir}" in
        /var/tmp/dingtalk-fedora-results.*) rm -rf -- "${result_dir}" ;;
        *) warn "Refusing to remove unexpected result directory: ${result_dir}" ;;
    esac
}
trap cleanup_results EXIT
download_result=${result_dir}/downloaded-deb
compat_result=${result_dir}/compat-rpms
dingtalk_result=${result_dir}/dingtalk-rpm

build_packages=(
    autoconf automake binutils bzip2 chrpath coreutils curl
    cyrus-sasl-devel desktop-file-utils findutils gcc gnutls-devel
    file gawk grep gzip libtool make pango-devel patch python3
    redhat-rpm-config rpm-build sed tar xz zstd
)

missing_packages=()
for package_name in "${build_packages[@]}"; do
    rpm -q "${package_name}" >/dev/null 2>&1 || missing_packages+=("${package_name}")
done

if ((${#missing_packages[@]})); then
    (( bootstrap_deps == 1 )) || \
        die "Missing build packages: ${missing_packages[*]}"
    pending_count=$(offline_queue_count)
    (( pending_count == 0 )) || \
        die "A DNF offline transaction with ${pending_count} cached packages is pending. Apply/reboot into it before installing build dependencies."

    if command -v dnf5 >/dev/null 2>&1; then
        dnf_command=dnf5
    elif command -v dnf >/dev/null 2>&1; then
        dnf_command=dnf
    else
        die "Neither dnf5 nor dnf is installed."
    fi
    info "Installing missing build dependencies"
    sudo "${dnf_command}" install -y "${missing_packages[@]}"
fi

if [[ -z ${deb_file} ]]; then
    DINGTALK_FEDORA_RESULT_FILE=${download_result} \
        "${script_dir}/scripts/download-dingtalk-deb.sh"
    mapfile -d '' -t downloaded_debs <"${download_result}"
    [[ ${#downloaded_debs[@]} -eq 1 && -f ${downloaded_debs[0]} ]] || \
        die "The official download did not produce one DEB file."
    deb_file=${downloaded_debs[0]}
else
    deb_file=$(realpath -- "${deb_file}")
    [[ -f ${deb_file} ]] || die "DEB file not found: ${deb_file}"
    info "Using local DEB: ${deb_file}"
fi

info "Building isolated compatibility libraries"
DINGTALK_FEDORA_RESULT_FILE=${compat_result} \
    "${script_dir}/scripts/build-compat.sh" "${output_dir}"

info "Converting $(basename -- "${deb_file}") to RPM"
if (( keep_work == 1 )); then
    DINGTALK_FEDORA_KEEP_WORK=1 \
        DINGTALK_FEDORA_RESULT_FILE=${dingtalk_result} \
        "${script_dir}/scripts/build-dingtalk-rpm.sh" "${deb_file}" "${output_dir}"
else
    DINGTALK_FEDORA_RESULT_FILE=${dingtalk_result} \
        "${script_dir}/scripts/build-dingtalk-rpm.sh" "${deb_file}" "${output_dir}"
fi

mapfile -d '' -t compat_rpms <"${compat_result}"
mapfile -d '' -t dingtalk_rpms <"${dingtalk_result}"
[[ ${#compat_rpms[@]} -eq 2 && ${#dingtalk_rpms[@]} -eq 1 ]] || \
    die "The build did not produce all three RPMs."
pangox_rpm=${compat_rpms[0]}
openldap_rpm=${compat_rpms[1]}
dingtalk_rpm=${dingtalk_rpms[0]}
[[ -f ${pangox_rpm} && -f ${openldap_rpm} && -f ${dingtalk_rpm} ]] || \
    die "A generated RPM disappeared before installation."

info "Generated packages:"
printf '  %s\n' "${pangox_rpm}" "${openldap_rpm}" "${dingtalk_rpm}"
(( build_only == 0 )) || exit 0

install_rpms=("${pangox_rpm}" "${openldap_rpm}" "${dingtalk_rpm}")
pending_count=$(offline_queue_count)
if (( pending_count > 0 )); then
    warn "Preserving an existing DNF offline queue with ${pending_count} cached packages."
    if ! rpm --nosignature -Uvh --test "${install_rpms[@]}"; then
        die "The local RPM transaction needs additional dependencies. Apply the pending offline update first, then rerun this installer."
    fi
    sudo rpm --nosignature -Uvh "${install_rpms[@]}"
else
    if command -v dnf5 >/dev/null 2>&1; then
        dnf_command=dnf5
    else
        dnf_command=dnf
    fi
    sudo "${dnf_command}" install -y --nogpgcheck "${install_rpms[@]}"
fi

"${script_dir}/scripts/verify-install.sh"
info "DingTalk installation completed successfully."

if (( launch_after == 1 )); then
    info "Starting DingTalk"
    nohup /usr/bin/dingtalk >/dev/null 2>&1 &
fi
