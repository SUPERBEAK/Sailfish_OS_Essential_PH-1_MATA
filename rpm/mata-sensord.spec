Name:           mata-sensord
Version:        1.0.0
Release:        1
Summary:        Essential Phone PH-1 SLPI sensor daemon (SNS_REG2 + SNS_SMGR)
License:        GPL-2.0-only
Source0:        mata-sensord.c
Source1:        mata-sensord.service
BuildRequires:  gcc
BuildRequires:  pkgconfig(libsystemd)
Requires:       systemd

%description
Open-source userspace SLPI sensor daemon for Essential Phone PH-1 (msm8998).
Serves Qualcomm SNS_REG2 over AF_QIPCRTR using read-only /persist/sensors/sns.reg,
brings up SLPI SNS_SMGR (9 hardware sensors), and exposes net.hadess.SensorProxy.

%prep
cp %{SOURCE0} .

%build
%{__cc} %{optflags} -O2 -Wall -pthread mata-sensord.c $(pkg-config --cflags --libs libsystemd) -lm -o mata-sensord

%install
install -Dm755 mata-sensord %{buildroot}%{_bindir}/mata-sensord
install -Dm644 %{SOURCE1} %{buildroot}%{_unitdir}/mata-sensord.service
mkdir -p %{buildroot}%{_unitdir}/multi-user.target.wants
ln -sf ../mata-sensord.service %{buildroot}%{_unitdir}/multi-user.target.wants/mata-sensord.service

%files
%{_bindir}/mata-sensord
%{_unitdir}/mata-sensord.service
%{_unitdir}/multi-user.target.wants/mata-sensord.service
