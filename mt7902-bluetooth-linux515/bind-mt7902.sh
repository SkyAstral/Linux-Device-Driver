#!/bin/bash
set -euo pipefail
exec 9>/run/lock/mt7902-bluetooth.lock
flock 9
modprobe btusb_mt7902
for dev in /sys/bus/usb/devices/*; do
 [[ -f "$dev/idVendor" && -f "$dev/idProduct" ]] || continue
 [[ $(cat "$dev/idVendor") == 13d3 && $(cat "$dev/idProduct") == 3596 ]] || continue
 iface="$(basename "$dev"):1.0"
 [[ -e /sys/bus/usb/devices/$iface ]] || continue
 if [[ -L /sys/bus/usb/devices/$iface/driver ]]; then
  driver=$(basename "$(readlink -f "/sys/bus/usb/devices/$iface/driver")")
  [[ $driver == btusb_mt7902 ]] && continue
  [[ $driver == btusb ]] || { echo "Unexpected driver: $driver" >&2; exit 1; }
  printf '%s' "$iface" > /sys/bus/usb/drivers/btusb/unbind
 fi
 if ! printf '%s' "$iface" > /sys/bus/usb/drivers/btusb_mt7902/bind; then
  printf '%s' "$iface" > /sys/bus/usb/drivers/btusb/bind || true
  exit 1
 fi
done

# 绑定完成后等待 HCI 管理接口就绪。保持服务处于启动中，避免 BlueZ 抢先开启扫描。
for interface in /sys/bus/usb/drivers/btusb_mt7902/*:1.0; do
    [[ -d "$interface" ]] || continue
    [[ $(cat "$interface/../idVendor") == 13d3 ]] || continue
    [[ $(cat "$interface/../idProduct") == 3596 ]] || continue

    deadline=$((SECONDS + 30))
    while true; do
        for host in "$interface"/bluetooth/hci[0-9]*; do
            [[ -d "$host" ]] || continue
            name=${host##*/}
            [[ $name =~ ^hci[0-9]+$ ]] || continue
            if /usr/bin/python3 -I /usr/local/libexec/mt7902-scan.py "$name"; then
                echo "[MT7902] $name 后台扫描参数已验证"
                continue 3
            fi
        done
        if (( SECONDS >= deadline )); then
            echo "[MT7902] $interface 等待蓝牙扫描参数生效超时" >&2
            exit 1
        fi
        sleep 0.5
    done
done
