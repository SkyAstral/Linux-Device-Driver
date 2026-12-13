#!/bin/bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
[[ $EUID == 0 ]] || { echo '请运行 sudo bash ./install.sh'; exit 1; }
command -v dkms >/dev/null
# 部署前校验共存组件，避免缺少文件时留下不完整的安装。
/usr/bin/python3 -I -c 'import ctypes, socket, struct, pathlib'
for file in coexist/scan.py coexist/mt7902-scan@.service coexist/91-mt7902-scan.rules; do
    [[ -s "$file" ]] || { echo "缺少共存组件 $file" >&2; exit 1; }
done
[[ -e /lib/modules/$(uname -r)/build/Makefile ]] || { echo '缺少当前内核头文件'; exit 1; }
backup=/var/lib/mt7902-bluetooth
if [[ ! -e $backup ]]; then
 install -d -m 700 "$backup"
 fw=/lib/firmware/mediatek/BT_RAM_CODE_MT7902_1_1_hdr.bin
 if [[ -e state/firmware.original ]]; then
  cp -a state/firmware.original "$backup/firmware.original"
 elif [[ -e state/firmware.absent ]]; then
  touch "$backup/firmware.absent"
 elif [[ -e $fw ]]; then
  cp -a "$fw" "$backup/firmware.original"
 else
  touch "$backup/firmware.absent"
 fi
fi
install -d /usr/src/btusb-mt7902-0.1
install -m 644 src/btusb_mt7902.c src/btintel.h src/btbcm.h src/btrtl.h src/Makefile dkms.conf /usr/src/btusb-mt7902-0.1/
if ! dkms status -m btusb-mt7902 -v 0.1 | grep -q .; then
 dkms add -m btusb-mt7902 -v 0.1
fi
if ! dkms status -m btusb-mt7902 -v 0.1 -k "$(uname -r)" | grep -q ': installed'; then
    dkms install -m btusb-mt7902 -v 0.1 -k "$(uname -r)"
fi
install -d /lib/firmware/mediatek
install -m 644 firmware/BT_RAM_CODE_MT7902_1_1_hdr.bin /lib/firmware/mediatek/
install -m 755 bind-mt7902.sh /usr/local/sbin/bind-mt7902-bluetooth
install -m 644 mt7902-bluetooth.service /etc/systemd/system/
install -m 644 71-mt7902-bluetooth.rules /etc/udev/rules.d/
printf '%s\n' 'options btusb_mt7902 enable_autosuspend=0' > /etc/modprobe.d/btusb-mt7902.conf
# 先安装服务和程序，再启用设备事件规则。模板服务由 udev 按控制器编号触发。
install -D -m 755 coexist/scan.py /usr/local/libexec/mt7902-scan.py
install -m 644 coexist/mt7902-scan@.service /etc/systemd/system/
install -m 644 coexist/91-mt7902-scan.rules /etc/udev/rules.d/
install -m 755 uninstall.sh "$backup/uninstall.sh"
depmod -a
systemctl daemon-reload
udevadm control --reload-rules
systemctl enable mt7902-bluetooth.service
systemctl start mt7902-bluetooth.service
systemctl enable bluetooth.service
# 已连接的设备不会再次触发 add，立即应用参数，不切换蓝牙电源。
for host in /sys/class/bluetooth/hci[0-9]*; do
    [[ -d "$host" ]] || continue
    [[ $(basename "$host") =~ ^hci[0-9]+$ ]] || continue
    [[ $(readlink -f "$host/device/driver") == /sys/bus/usb/drivers/btusb_mt7902 ]] || continue
    [[ $(cat "$host/device/../idVendor") == 13d3 ]] || continue
    [[ $(cat "$host/device/../idProduct") == 3596 ]] || continue
    systemctl start "mt7902-scan@${host##*/}.service"
done
echo '已安装 MT7902 共存配置，低功耗蓝牙后台扫描间隔 1 秒，窗口 5 毫秒。'
echo '永久配置已安装；当前工作中的蓝牙不会重新绑定。'
echo '检查：dkms status; systemctl status mt7902-bluetooth.service; bluetoothctl show'
echo '卸载：sudo bash /var/lib/mt7902-bluetooth/uninstall.sh'
echo '内核升级时 DKMS 会尝试重编译；若新内核接口不兼容，需要更新适配源码。'
