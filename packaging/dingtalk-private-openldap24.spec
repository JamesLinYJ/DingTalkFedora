# SPDX-License-Identifier: Apache-2.0

%global debug_package %{nil}
%global compat_libdir %{_libdir}/dingtalk-compat

Name:           dingtalk-private-openldap24
Version:        2.4.59
Release:        1%{?dist}
Summary:        Private OpenLDAP 2.4 ABI runtime for DingTalk

License:        OLDAP-2.8
URL:            https://www.openldap.org/
Source0:        https://www.openldap.org/software/download/OpenLDAP/openldap-release/openldap-%{version}.tgz
Patch0:         openldap-debian-symbol-versions.patch

BuildRequires:  autoconf
BuildRequires:  automake
BuildRequires:  binutils
BuildRequires:  chrpath
BuildRequires:  cyrus-sasl-devel
BuildRequires:  gcc
BuildRequires:  gnutls-devel
BuildRequires:  libtool
BuildRequires:  make

Provides:       bundled(openldap) = %{version}
# Some DingTalk releases ask for the non-threaded SONAME. The packaged alias
# intentionally resolves it to OpenLDAP's thread-safe libldap_r build.
Provides:       libldap-2.4.so.2()(64bit)

%description
The final OpenLDAP 2.4 client libraries, rebuilt against current Red Hat
family runtimes and exporting Debian's OPENLDAP_2.4_2 symbol version. The
libraries live in a DingTalk-only directory and do not replace the system
OpenLDAP stack.

%prep
%autosetup -p1 -n openldap-%{version}

# OpenLDAP 2.4 predates current Automake. Regenerate configure while retaining
# the upstream hand-written Makefiles.
sed -i 's@^AM_INIT_AUTOMAKE.*@AC_PROG_MAKE_SET@' configure.in
AUTOMAKE=%{_bindir}/true autoreconf -f -i

%build
%set_build_flags
export CFLAGS="${CFLAGS} -std=gnu17 -Wno-error=implicit-int -Wno-error=implicit-function-declaration -Wno-error=incompatible-pointer-types -Wno-error=int-conversion"
%configure \
    --disable-slapd \
    --disable-static \
    --enable-shared \
    --with-cyrus-sasl \
    --without-fetch \
    --with-gnu-ld \
    --with-pic \
    --with-threads \
    --with-tls=gnutls

%make_build depend
%make_build

%install
install -d -m 0755 %{buildroot}%{compat_libdir}

install -p -m 0755 libraries/liblber/.libs/liblber-2.4.so.2.11.7 \
    %{buildroot}%{compat_libdir}/liblber-2.4.so.2.11.7
ln -s liblber-2.4.so.2.11.7 \
    %{buildroot}%{compat_libdir}/liblber-2.4.so.2

install -p -m 0755 libraries/libldap_r/.libs/libldap_r-2.4.so.2.11.7 \
    %{buildroot}%{compat_libdir}/libldap_r-2.4.so.2.11.7
chrpath --delete %{buildroot}%{compat_libdir}/libldap_r-2.4.so.2.11.7
ln -s libldap_r-2.4.so.2.11.7 \
    %{buildroot}%{compat_libdir}/libldap_r-2.4.so.2
ln -s libldap_r-2.4.so.2 \
    %{buildroot}%{compat_libdir}/libldap-2.4.so.2

%check
readelf --version-info %{buildroot}%{compat_libdir}/liblber-2.4.so.2.11.7 | \
    grep -q OPENLDAP_2.4_2
readelf --version-info %{buildroot}%{compat_libdir}/libldap_r-2.4.so.2.11.7 | \
    grep -q OPENLDAP_2.4_2

if readelf -d %{buildroot}%{compat_libdir}/libldap_r-2.4.so.2.11.7 | \
    grep -Eq 'RPATH|RUNPATH'; then
    echo 'Unexpected RPATH/RUNPATH in packaged libldap_r'
    exit 1
fi

LD_LIBRARY_PATH=%{buildroot}%{compat_libdir} \
    ldd -r %{buildroot}%{compat_libdir}/libldap_r-2.4.so.2.11.7 \
    > openldap-ldd.txt
if grep -Eq 'not found|undefined symbol' openldap-ldd.txt; then
    cat openldap-ldd.txt
    exit 1
fi

%files
%license COPYRIGHT LICENSE
%{compat_libdir}/liblber-2.4.so.2
%{compat_libdir}/liblber-2.4.so.2.11.7
%{compat_libdir}/libldap-2.4.so.2
%{compat_libdir}/libldap_r-2.4.so.2
%{compat_libdir}/libldap_r-2.4.so.2.11.7

%changelog
* Sun Aug 23 2026 DingTalk Fedora contributors - 2.4.59-1
- Build the OpenLDAP 2.4 ABI in a private DingTalk runtime directory.
