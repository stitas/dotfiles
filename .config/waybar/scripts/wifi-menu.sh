#!/usr/bin/env bash

# Async Rofi Wi-Fi menu: cached networks first, then newly scanned networks.
REFRESH='↻ Refresh Wi-Fi networks'

workdir=$(mktemp -d) || exit 1
fifo="$workdir/network-list"
mkfifo "$fifo" || exit 1
producer_pid=''

cleanup() {
    if [[ -n "$producer_pid" ]]; then
        kill "$producer_pid" 2>/dev/null || :
        wait "$producer_pid" 2>/dev/null || :
    fi
    rm -rf -- "$workdir"
}
trap cleanup EXIT

# nmcli -e no preserves SSIDs containing colons. Parse fields from the right
# because the SSID itself can contain colons.
read_networks() {
    nmcli -t -e no -f IN-USE,SSID,SIGNAL,SECURITY \
        dev wifi list --rescan "$1" 2>/dev/null
}

# Format cached networks, keeping the strongest/first AP per SSID.
show_cached() {
    awk -F: '
        function ssid(    s, i) {
            s = $2
            for (i = 3; i <= NF - 2; i++) s = s ":" $i
            return s
        }
        NF >= 4 {
            name = ssid()
            if (name == "" || seen[name]++) next
            marker = ($1 == "*") ? "*" : " "
            security = ($NF == "" || $NF == "--") ? "open" : $NF
            printf "%-2s%s (%s%%) [%s]\n", marker, name, $(NF-1), security
        }
    ' "$workdir/cached"
}

# Show only SSIDs missing from the cached list (no duplicated rows).
show_new() {
    awk -F: '
        function ssid(    s, i) {
            s = $2
            for (i = 3; i <= NF - 2; i++) s = s ":" $i
            return s
        }
        FILENAME == ARGV[1] {
            if (NF >= 4) {
                name = ssid()
                if (name != "") seen[name] = 1
            }
            next
        }
        NF >= 4 {
            name = ssid()
            if (name == "" || seen[name]++) next
            marker = ($1 == "*") ? "*" : " "
            security = ($NF == "" || $NF == "--") ? "open" : $NF
            printf "%-2s%s (%s%%) [%s]\n", marker, name, $(NF-1), security
        }
    ' "$workdir/cached" -
}

check_captive_portal() {
    sleep 1
    case "$(nmcli networking connectivity check)" in
        portal)
            notify-send "Wi-Fi" "Login required for $ssid"
            xdg-open 'http://neverssl.com/' >/dev/null 2>&1 &
            ;;
        full)
            notify-send "Wi-Fi" "Connected to $ssid"
            ;;
        limited)
            notify-send "Wi-Fi" "Connected to $ssid, but Internet access is limited"
            ;;
    esac
}

while :; do
    # Cached AP list: no scan, so opening Rofi stays fast.
    read_networks no > "$workdir/cached" || :

    # FIFO stays open until the background scan finishes. Rofi reads its
    # output asynchronously, showing a built-in Loading... overlay meanwhile.
    {
        printf '%s\n' "$REFRESH"
        show_cached
        read_networks yes | show_new
    } > "$fifo" &
    producer_pid=$!

    choice=$(
        rofi -dmenu -i -p 'Wi-Fi' \
            -async-pre-read 0 \
            -theme-str 'inputbar { children: [prompt, entry, overlay, case-indicator]; }' \
            < "$fifo"
    )
    result=$?

    kill "$producer_pid" 2>/dev/null || :
    wait "$producer_pid" 2>/dev/null || :
    producer_pid=''

    [[ $result -eq 0 && -n "$choice" ]] || exit 0
    [[ "$choice" == "$REFRESH" ]] && continue

    # Strip marker and display-only metadata.
    ssid=$(printf '%s\n' "$choice" |
        sed -E 's/^[* ]{2}//; s/ \([0-9]+%\) \[[^]]*\]$//')
    [[ -n "$ssid" ]] || exit 0
    break
done

# Already connected.
if nmcli -t -e no -f ACTIVE,SSID dev wifi list --rescan no 2>/dev/null |
    grep -Fxq -- "yes:$ssid"; then
    check_captive_portal
    exit 0
fi

# Existing saved profile or open network.
if nmcli dev wifi connect "$ssid"; then
    check_captive_portal
    exit 0
fi

# An unsaved secured network may require a password.
security=$(
    nmcli -t -e no -f SSID,SECURITY dev wifi list --rescan no 2>/dev/null |
    awk -F: -v wanted="$ssid" '
        {
            network = $1
            for (i = 2; i < NF; i++) network = network ":" $i
            if (network == wanted) { print $NF; exit }
        }'
)

if [[ -z "$security" || "$security" == '--' ]]; then
    notify-send 'Wi-Fi' "Failed to connect to $ssid"
    exit 1
fi

password=$(rofi -dmenu -password -p "Password for $ssid")
[[ -n "$password" ]] || exit 0

if nmcli dev wifi connect "$ssid" password "$password"; then
    check_captive_portal
else
    notify-send 'Wi-Fi' "Failed to connect to $ssid"
    exit 1
fi