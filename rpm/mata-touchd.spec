Name:           mata-touchd
Version:        1.0.0
Release:        1
Summary:        Essential Phone PH-1 QTC800S SLPI FastRPC touchscreen daemon
License:        GPL-2.0-only
Source0:        mata-touchd.c
Source1:        mata-touchd.service
BuildRequires:  gcc
Requires:       systemd

%description
Open-source userspace touchscreen daemon for Essential Phone PH-1 (msm8998).
Bridges Qualcomm QTC800S SLPI FastRPC touch events to Linux /dev/uinput with
native DRM DPMS suspend/resume recovery.

%prep
cp %{SOURCE0} .

%build
%{__cc} %{optflags} -O2 -Wall -pthread mata-touchd.c -o mata-touchd

%install
install -Dm755 mata-touchd %{buildroot}%{_bindir}/mata-touchd
install -Dm644 %{SOURCE1} %{buildroot}%{_unitdir}/mata-touchd.service
mkdir -p %{buildroot}%{_unitdir}/multi-user.target.wants
ln -sf ../mata-touchd.service %{buildroot}%{_unitdir}/multi-user.target.wants/mata-touchd.service

%files
%{_bindir}/mata-touchd
%{_unitdir}/mata-touchd.service
%{_unitdir}/multi-user.target.wants/mata-touchd.service
