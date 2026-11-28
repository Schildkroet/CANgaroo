# RPM package of an already built CANgaroo (no build in here: the CI builds
# bin/cangaroo with qmake6 first and points the package at the source tree).
#
#   rpmbuild -bb packaging/cangaroo.spec \
#     --define "cg_version 0.7.3" --define "cg_srcroot $PWD"
#
# Requires: are generated from the binary's own libraries (rpm's ELF scan), so
# they follow what the build on that Fedora release links, libpython included.

%global debug_package %{nil}

Name:           cangaroo
Version:        %{cg_version}
Release:        1%{?dist}
Summary:        CAN bus analyzer and visualization tool
License:        GPL-2.0-or-later
URL:            https://github.com/Schildkroet/CANgaroo

Requires:       polkit
Requires:       iproute

%description
CANgaroo is an open-source CAN bus analyzer with support for SocketCAN
interfaces, DBC file parsing, trace recording, and Python scripting.

%install
install -Dm755 %{cg_srcroot}/bin/cangaroo %{buildroot}%{_bindir}/cangaroo
install -Dm644 %{cg_srcroot}/cangaroo.desktop %{buildroot}%{_datadir}/applications/cangaroo.desktop
install -Dm644 %{cg_srcroot}/src/assets/cangaroo.png %{buildroot}%{_datadir}/icons/hicolor/256x256/apps/cangaroo.png
install -Dm644 %{cg_srcroot}/packaging/10-cangaroo-socketcan.rules %{buildroot}%{_datadir}/polkit-1/rules.d/10-cangaroo-socketcan.rules
# libcanlib is built from Kvaser's linuxcan source in the CI; no package provides it
mkdir -p %{buildroot}%{_libdir}
for f in /usr/lib/libcanlib*.so* /usr/local/lib/libcanlib*.so*; do
    [ -e "$f" ] && cp -P "$f" %{buildroot}%{_libdir}/
done
true

%post -p /sbin/ldconfig
%postun -p /sbin/ldconfig

%files
%{_bindir}/cangaroo
%{_datadir}/applications/cangaroo.desktop
%{_datadir}/icons/hicolor/256x256/apps/cangaroo.png
%{_datadir}/polkit-1/rules.d/10-cangaroo-socketcan.rules
%{_libdir}/libcanlib*
