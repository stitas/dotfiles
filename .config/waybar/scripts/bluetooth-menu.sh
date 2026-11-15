
#!/usr/bin/env bash

powered="$(bluetoothctl show | awk '/Powered:/ {print $2}')"

if [ "$powered" != "yes" ]; then
    choice="$(printf "Enable Bluetooth\n" | rofi -dmenu -p "Bluetooth")"
    [ "$choice" = "Enable Bluetooth" ] && bluetoothctl power on
    exit 0
fi

# Remove a previously paired device.
remove_device() {
    paired="$(bluetoothctl devices Paired | sed 's/^Device //')"

    if [ -z "$paired" ]; then
        notify-send "Bluetooth" "No paired devices found"
        return
    fi

    device="$(printf '%s\n' "$paired" |
        rofi -dmenu -i -p "Remove device")"

    [ -z "$device" ] && return

    mac="${device%% *}"
    name="${device#* }"

    confirm="$(printf "No\nYes, remove\n" |
        rofi -dmenu -p "Remove $name?")"

    if [ "$confirm" = "Yes, remove" ]; then
        if bluetoothctl remove "$mac"; then
            notify-send "Bluetooth" "Removed $name"
        else
            notify-send "Bluetooth" "Failed to remove $name"
        fi
    fi
}

devices="$(bluetoothctl devices | sed 's/^Device //')"

choice="$(
{
    printf "Disable Bluetooth\n"
    printf "Scan for devices\n"
    printf "Remove paired device\n"
    printf "%s\n" "$devices"
} | rofi -dmenu -i -p "Bluetooth"
)"

case "$choice" in
    "Disable Bluetooth")
        bluetoothctl power off
        ;;
    "Scan for devices")
        bluetoothctl --timeout 5 scan on >/dev/null 2>&1
        ;;
    "Remove paired device")
        remove_device
        ;;
    "")
        exit 0
        ;;
    *)
        mac="${choice%% *}"
        info="$(bluetoothctl info "$mac")"

        if printf '%s\n' "$info" | grep -q "Connected: yes"; then
            bluetoothctl disconnect "$mac"
        else
            bluetoothctl connect "$mac"
        fi
        ;;
esac
