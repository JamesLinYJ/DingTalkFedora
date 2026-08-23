# SPDX-License-Identifier: Apache-2.0

%global debug_package %{nil}
%global compat_libdir %{_libdir}/dingtalk-compat

Name:           dingtalk-private-pangox
Version:        0.0.2
Release:        1%{?dist}
Summary:        Private Pangox runtime for the DingTalk Linux client

License:        LGPL-2.0-or-later
URL:            https://download.gnome.org/sources/pangox-compat/0.0/
Source0:        %{url}pangox-compat-%{version}.tar.xz
Patch0:         pangox-compat-modern-pango.patch

BuildRequires:  gcc
BuildRequires:  make
BuildRequires:  pango-devel

Provides:       bundled(pangox-compat) = %{version}

%description
The obsolete Pangox shared library required by DingTalk, rebuilt against the
host Pango stack and installed in a DingTalk-only library directory. It does
not replace or override distribution Pango packages for other applications.

%prep
%autosetup -p1 -n pangox-compat-%{version}

%build
%set_build_flags
%configure --disable-static
%make_build

%install
install -d -m 0755 %{buildroot}%{compat_libdir}
install -p -m 0755 .libs/libpangox-1.0.so.0.0.0 \
    %{buildroot}%{compat_libdir}/libpangox-1.0.so.0.0.0
ln -s libpangox-1.0.so.0.0.0 \
    %{buildroot}%{compat_libdir}/libpangox-1.0.so.0

install -D -p -m 0644 pangox.aliases \
    %{buildroot}%{_datadir}/dingtalk-fedora/pangox.aliases
cat > %{buildroot}%{_datadir}/dingtalk-fedora/pangox.rc <<'EOF'
[PangoX]
AliasFiles=/usr/share/dingtalk-fedora/pangox.aliases
EOF

%check
LD_LIBRARY_PATH=%{buildroot}%{compat_libdir} \
    ldd -r %{buildroot}%{compat_libdir}/libpangox-1.0.so.0.0.0 \
    > pangox-ldd.txt
if grep -Eq 'not found|undefined symbol' pangox-ldd.txt; then
    cat pangox-ldd.txt
    exit 1
fi

%files
%license COPYING
%doc AUTHORS NEWS README
%{compat_libdir}/libpangox-1.0.so.0
%{compat_libdir}/libpangox-1.0.so.0.0.0
%{_datadir}/dingtalk-fedora/pangox.aliases
%{_datadir}/dingtalk-fedora/pangox.rc

%changelog
* Sun Aug 23 2026 DingTalk Fedora contributors - 0.0.2-1
- Rebuild Pangox in a private DingTalk runtime directory.
