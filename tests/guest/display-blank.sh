# Display blanking: consoleblank=300 active (seconds since boot shown for reference).
echo "uptime: $(cut -d' ' -f1 /proc/uptime) s, consoleblank: $(cat /sys/module/kernel/parameters/consoleblank) s"
[ "$(cat /sys/module/kernel/parameters/consoleblank)" = 300 ]
