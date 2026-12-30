%define device mata
%define vendor essential

%define vendor_pretty Essential
%define device_pretty Phone PH-1

# Community mainline HW adaptation (no libhybris)
#define community_adaptation 1
%define native_build 1

# 5.71" 1312x2560 -> 4.5 / 5.71 * 1312 / 540 = 1.915 -> 2.0
%define pixel_ratio 2.0

%include droid-configs-device/droid-configs.inc
%include patterns/patterns-sailfish-device-adaptation-mata.inc
%include patterns/patterns-sailfish-device-configuration-mata.inc
