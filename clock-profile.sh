#!/usr/bin/env bash
# Applies the clock mode ClockProfile.lua writes, and returns to auto when the game is closed.
set -uo pipefail

GAME_DIRECTORY="${1:?usage: clock-profile.sh GAME_DIRECTORY}"
MODE_FILE_PATH="$GAME_DIRECTORY/reframework/data/ClockMode.txt"
GPU_DEVICE_PATH=/sys/class/drm/card0/device
PRIV_WRITE_COMMAND=/usr/bin/steamos-polkit-helpers/steamos-priv-write
GPU_PIN_MHZ=1600
CPU_PIN_MHZ=3500
CPU_CORES="0 1 2 3"

write_clock() {
  "$PRIV_WRITE_COMMAND" "$GPU_DEVICE_PATH/pp_od_clk_voltage" "$1" >/dev/null
}

set_auto() {
  "$PRIV_WRITE_COMMAND" "$GPU_DEVICE_PATH/power_dpm_force_performance_level" manual >/dev/null
  write_clock r
  write_clock c
  "$PRIV_WRITE_COMMAND" "$GPU_DEVICE_PATH/power_dpm_force_performance_level" auto >/dev/null
}

set_gpu_pin() {
  local clock_mhz="$1"
  "$PRIV_WRITE_COMMAND" "$GPU_DEVICE_PATH/power_dpm_force_performance_level" manual >/dev/null
  write_clock r
  write_clock "s 0 $clock_mhz"
  write_clock "s 1 $clock_mhz"
  write_clock c
}

set_cpu_pin() {
  "$PRIV_WRITE_COMMAND" "$GPU_DEVICE_PATH/power_dpm_force_performance_level" manual >/dev/null
  write_clock r
  local core_index
  for core_index in $CPU_CORES; do
    write_clock "p $core_index 0 $CPU_PIN_MHZ"
  done
  write_clock c
}

applied_mode=""
while true; do
  mode_name=auto
  if pgrep -f 'MonsterHunterWilds\.exe' >/dev/null && [ -f "$MODE_FILE_PATH" ]; then
    read -r mode_name _ < "$MODE_FILE_PATH" || mode_name=auto
  fi

  if [ "$mode_name" != "$applied_mode" ]; then
    case "$mode_name" in
      gpu) set_gpu_pin "$GPU_PIN_MHZ" ;;
      gpu[0-9]*) set_gpu_pin "${mode_name#gpu}" ;;
      cpu) set_cpu_pin ;;
      *) mode_name=auto; set_auto ;;
    esac
    echo "clock mode: $mode_name"
    applied_mode="$mode_name"
  fi

  sleep 2
done
