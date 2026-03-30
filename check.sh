#!/usr/bin/env bash
# ============================================================
#  MacBook Pro M1 — Second-Hand Buyer's Health Check
#  Usage: bash <(curl -fsSL https://YOUR_URL/check.sh)
#  Requires: macOS 12+ on Apple Silicon (M1/M1 Pro/M1 Max)
# ============================================================

set -euo pipefail

# ── Colours ─────────────────────────────────────────────────
RED='\033[0;31m'
YEL='\033[0;33m'
GRN='\033[0;32m'
CYN='\033[0;36m'
BLD='\033[1m'
DIM='\033[2m'
RST='\033[0m'

PASS="${GRN}✔${RST}"
WARN="${YEL}⚠${RST}"
FAIL="${RED}✖${RST}"
INFO="${CYN}ℹ${RST}"

# ── Helpers ──────────────────────────────────────────────────
section() { echo; echo -e "${BLD}${CYN}━━━  $1  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RST}"; }
row()     { printf "  %-36s %s\n" "$1" "$2"; }

require_root() {
  if [[ $EUID -ne 0 ]]; then
    echo -e "${WARN}  Some checks need sudo. Re-run with: ${BLD}sudo bash <(curl ...)${RST}"
    echo -e "  Continuing without root — some values will be unavailable."
    HAS_ROOT=false
  else
    HAS_ROOT=true
  fi
}

spx() {
  # system_profiler helper — returns value for a key inside a data type
  system_profiler "$1" 2>/dev/null
}

# ── Score tracker ────────────────────────────────────────────
ISSUES=0
WARNINGS=0

flag_issue()   { ISSUES=$((ISSUES+1)); }
flag_warning() { WARNINGS=$((WARNINGS+1)); }

# ════════════════════════════════════════════════════════════
echo
echo -e "${BLD}  MacBook Pro M1 — Second-Hand Buyer's Health Check${RST}"
echo -e "${DIM}  $(date)${RST}"
echo

require_root

# ════════════════════════════════════════════════════════════
section "1 · SYSTEM IDENTITY"

MODEL=$(system_profiler SPHardwareDataType 2>/dev/null | awk -F': ' '/Model Name/{print $2}')
CHIP=$(system_profiler SPHardwareDataType 2>/dev/null | awk -F': ' '/Chip/{print $2}')
SERIAL=$(system_profiler SPHardwareDataType 2>/dev/null | awk -F': ' '/Serial Number \(system\)/{print $2}')
RAM=$(system_profiler SPHardwareDataType 2>/dev/null | awk -F': ' '/Memory/{print $2}')
MACOS=$(sw_vers -productVersion)
BUILD=$(sw_vers -buildVersion)

row "Model" "${MODEL:-Unknown}"
row "Chip" "${CHIP:-Unknown}"
row "Serial Number" "${SERIAL:-Unknown}"
row "RAM" "${RAM:-Unknown}"
row "macOS Version" "${MACOS} (${BUILD})"

# Verify this is actually Apple Silicon
if echo "${CHIP}" | grep -qiE "M1|M2|M3|M4"; then
  row "Apple Silicon" "$PASS Confirmed (${CHIP})"
else
  row "Apple Silicon" "$WARN Could not confirm — check manually"
  flag_warning
fi

# ════════════════════════════════════════════════════════════
section "2 · BATTERY HEALTH"

BATT=$(system_profiler SPPowerDataType 2>/dev/null)

CYCLE=$(echo "$BATT" | awk -F': ' '/Cycle Count/{print $2}' | tr -d ' ')
CONDITION=$(echo "$BATT" | awk -F': ' '/Condition/{print $2}' | tr -d ' ')
MAX_CAP=$(echo "$BATT" | awk -F': ' '/Maximum Capacity/{print $2}' | tr -d ' ')
CHARGING=$(echo "$BATT" | awk -F': ' '/Charging/{print $2}' | tr -d ' ')
PRESENT=$(echo "$BATT" | awk -F': ' '/Battery Installed/{print $2}' | tr -d ' ')

row "Battery Present" "${PRESENT:-Yes}"
row "Cycle Count" "${CYCLE:-N/A}"
row "Maximum Capacity" "${MAX_CAP:-N/A}"
row "Condition" "${CONDITION:-N/A}"
row "Currently Charging" "${CHARGING:-N/A}"

# Thresholds: Apple considers <80% degraded; >500 cycles is worn
if [[ -n "$CYCLE" && "$CYCLE" =~ ^[0-9]+$ ]]; then
  if   (( CYCLE < 200 )); then row "Cycle Assessment" "$PASS Excellent (< 200)"
  elif (( CYCLE < 400 )); then row "Cycle Assessment" "$PASS Good (< 400)"
  elif (( CYCLE < 600 )); then row "Cycle Assessment" "$WARN Moderate (< 600) — negotiate price"
                                flag_warning
  else                         row "Cycle Assessment" "$FAIL High wear (≥ 600) — battery likely needs replacement soon"
                                flag_issue
  fi
fi

CAP_NUM=$(echo "$MAX_CAP" | tr -d '%')
if [[ -n "$CAP_NUM" && "$CAP_NUM" =~ ^[0-9]+$ ]]; then
  if   (( CAP_NUM >= 90 )); then row "Capacity Assessment" "$PASS Excellent (≥ 90%)"
  elif (( CAP_NUM >= 80 )); then row "Capacity Assessment" "$PASS Acceptable (≥ 80%)"
  elif (( CAP_NUM >= 70 )); then row "Capacity Assessment" "$WARN Degraded (< 80%) — negotiate price"
                                  flag_warning
  else                            row "Capacity Assessment" "$FAIL Severely degraded (< 70%) — replacement needed"
                                  flag_issue
  fi
fi

if [[ "$CONDITION" == "Service Recommended" ]]; then
  row "Battery Warning" "$FAIL Apple flagged this battery for service"
  flag_issue
fi

# ════════════════════════════════════════════════════════════
section "3 · STORAGE HEALTH"

STORAGE=$(system_profiler SPNVMeDataType 2>/dev/null)
DISK_MODEL=$(echo "$STORAGE" | awk -F': ' '/Model/{print $2}' | head -1 | xargs)
DISK_SIZE=$(diskutil info / 2>/dev/null | awk -F': ' '/Disk Size/{print $2}' | xargs)
FREE=$(df -h / 2>/dev/null | awk 'NR==2{print $4}')
USED_PCT=$(df -h / 2>/dev/null | awk 'NR==2{print $5}')

row "NVMe Model" "${DISK_MODEL:-N/A}"
row "Total Disk Size" "${DISK_SIZE:-N/A}"
row "Free Space" "${FREE:-N/A}"
row "Used" "${USED_PCT:-N/A}"

# SMART status
SMART=$(diskutil info disk0 2>/dev/null | awk -F': ' '/SMART Status/{print $2}' | xargs)
if [[ "$SMART" == "Verified" ]]; then
  row "SMART Status" "$PASS Verified"
elif [[ -n "$SMART" ]]; then
  row "SMART Status" "$FAIL ${SMART} — storage may be failing"
  flag_issue
else
  row "SMART Status" "$WARN Could not read (NVMe on Apple Silicon may be limited)"
fi

# ════════════════════════════════════════════════════════════
section "4 · CAMERA & MICROPHONE"

# Camera
CAM=$(system_profiler SPCameraDataType 2>/dev/null)
CAM_MODEL=$(echo "$CAM" | awk -F': ' '/Model ID|Unique ID/{print $2}' | head -1 | xargs)
if echo "$CAM" | grep -qi "FaceTime\|camera"; then
  row "FaceTime Camera" "$PASS Detected"
else
  row "FaceTime Camera" "$FAIL Not detected — hardware issue or driver missing"
  flag_issue
fi

# Microphone
MIC=$(system_profiler SPAudioDataType 2>/dev/null)
if echo "$MIC" | grep -qi "microphone\|built-in"; then
  row "Built-in Microphone" "$PASS Detected"
else
  row "Built-in Microphone" "$WARN Could not confirm — test manually in System Settings → Sound"
  flag_warning
fi

# Speakers
if echo "$MIC" | grep -qi "speaker\|built-in"; then
  row "Built-in Speakers" "$PASS Detected"
else
  row "Built-in Speakers" "$WARN Could not confirm — test manually"
  flag_warning
fi

# ════════════════════════════════════════════════════════════
section "5 · WIRELESS & CONNECTIVITY"

# Wi-Fi
WIFI=$(system_profiler SPAirPortDataType 2>/dev/null)
WIFI_CARD=$(echo "$WIFI" | awk -F': ' '/Card Type/{print $2}' | head -1 | xargs)
WIFI_FW=$(echo "$WIFI" | awk -F': ' '/Firmware Version/{print $2}' | head -1 | xargs)

if [[ -n "$WIFI_CARD" ]]; then
  row "Wi-Fi Card" "$PASS ${WIFI_CARD}"
else
  row "Wi-Fi Card" "$FAIL Not detected"
  flag_issue
fi

# Check Wi-Fi 6 support (expected on M1)
if echo "$WIFI" | grep -qi "802.11ax\|Wi-Fi 6"; then
  row "Wi-Fi 6 (802.11ax)" "$PASS Supported"
else
  row "Wi-Fi 6 (802.11ax)" "$WARN Not confirmed — M1 MacBooks should support Wi-Fi 6"
  flag_warning
fi

# Bluetooth
BT=$(system_profiler SPBluetoothDataType 2>/dev/null)
BT_VER=$(echo "$BT" | awk -F': ' '/LMP Version/{print $2}' | head -1 | xargs)
if echo "$BT" | grep -qi "connected\|hardware"; then
  row "Bluetooth" "$PASS Detected (${BT_VER:-version unknown})"
else
  row "Bluetooth" "$WARN Could not confirm Bluetooth hardware"
  flag_warning
fi

# Thunderbolt ports
TB=$(system_profiler SPThunderboltDataType 2>/dev/null)
TB_COUNT=$(echo "$TB" | grep -c "Thunderbolt Bus" || true)
if (( TB_COUNT > 0 )); then
  row "Thunderbolt Buses" "$PASS ${TB_COUNT} bus(es) detected"
else
  row "Thunderbolt Buses" "$WARN No Thunderbolt buses found — check USB-C ports"
  flag_warning
fi

# USB
USB=$(system_profiler SPUSBDataType 2>/dev/null | grep -c "Host Controller" || true)
row "USB Controllers" "$INFO ${USB} controller(s)"

# ════════════════════════════════════════════════════════════
section "6 · MDM / CORPORATE LOCK  ⚠ CRITICAL"

echo -e "  ${DIM}MDM = Mobile Device Management. A company can remotely wipe or lock"
echo -e "  this Mac even after a factory reset if an MDM profile was enrolled.${RST}"
echo

# Check enrollment via profiles command
if command -v profiles &>/dev/null; then
  MDM_STATUS=$(profiles status -type enrollment 2>/dev/null || true)

  if echo "$MDM_STATUS" | grep -q "MDM enrollment: Yes"; then
    row "MDM Enrolled" "$FAIL YES — this Mac is enrolled in an MDM"
    row "" "${RED}  → The organisation can remotely wipe/lock it. DO NOT BUY unless${RST}"
    row "" "${RED}    the seller provides proof it was removed from their MDM.${RST}"
    flag_issue
  elif echo "$MDM_STATUS" | grep -q "MDM enrollment: No"; then
    row "MDM Enrolled" "$PASS No MDM enrollment detected"
  else
    row "MDM Enrolled" "$WARN Could not determine — run: ${BLD}sudo profiles status -type enrollment${RST}"
    flag_warning
  fi

  # DEP / ADE profile (persists across wipes)
  if echo "$MDM_STATUS" | grep -qi "DEP enrolled: Yes\|User Approved: Yes"; then
    row "DEP/ADE Enrolled" "$FAIL Device Enrollment Program active — tied to an organisation"
    flag_issue
  elif echo "$MDM_STATUS" | grep -qi "DEP enrolled: No"; then
    row "DEP/ADE (ADE)" "$PASS Not DEP enrolled"
  else
    row "DEP/ADE (ADE)" "$WARN Run: ${BLD}sudo profiles status -type enrollment${RST} to verify"
  fi
else
  row "MDM Check" "$WARN 'profiles' command unavailable — run with sudo to check"
  flag_warning
fi

# Check for installed configuration profiles
if [[ "$HAS_ROOT" == true ]]; then
  PROFILE_COUNT=$(profiles -P 2>/dev/null | grep -c "profileIdentifier" || true)
  if (( PROFILE_COUNT > 0 )); then
    row "Config Profiles" "$WARN ${PROFILE_COUNT} profile(s) installed — review them"
    flag_warning
  else
    row "Config Profiles" "$PASS No configuration profiles installed"
  fi
else
  row "Config Profiles" "$INFO Re-run with sudo for full profile inspection"
fi

# ════════════════════════════════════════════════════════════
section "7 · FIND MY / ACTIVATION LOCK"

echo -e "  ${DIM}If Find My is ON with a linked Apple ID, the new owner CANNOT activate"
echo -e "  the Mac after a wipe. Always ask the seller to sign out of iCloud first.${RST}"
echo

# iCloud / Apple ID sign-in status
ICLOUD_USER=$(defaults read MobileMeAccounts 2>/dev/null | grep AccountID | awk -F'"' '{print $2}' || true)
if [[ -n "$ICLOUD_USER" ]]; then
  row "iCloud Account" "$WARN Signed in as: ${ICLOUD_USER}"
  row "" "${YEL}  → Seller MUST sign out of iCloud before sale${RST}"
  row "" "${YEL}    (System Settings → Apple ID → Sign Out)${RST}"
  flag_warning
else
  row "iCloud Account" "$PASS No iCloud account signed in"
fi

# Attempt to check Activation Lock via system check (M1 only)
ACLOCK=$(nvram -x ac-boot-failure-count 2>/dev/null || true)
if [[ -n "$ACLOCK" ]]; then
  row "Activation Lock Note" "$WARN Boot-failure count NVRAM key present: ${ACLOCK}"
fi

echo -e "  ${DIM}Manual verification: System Settings → Apple ID → scroll to bottom${RST}"
echo -e "  ${DIM}Or check: https://checkcoverage.apple.com with the serial: ${SERIAL}${RST}"

# ════════════════════════════════════════════════════════════
section "8 · SECURITY & INTEGRITY"

# SIP
SIP=$(csrutil status 2>/dev/null | grep -oE "enabled|disabled" || true)
if [[ "$SIP" == "enabled" ]]; then
  row "System Integrity Protection" "$PASS Enabled"
elif [[ "$SIP" == "disabled" ]]; then
  row "System Integrity Protection" "$FAIL DISABLED — someone turned this off"
  row "" "${RED}  → Requires booting into Recovery. Indicates tampering or jailbreak attempts.${RST}"
  flag_issue
else
  row "System Integrity Protection" "$WARN Could not read SIP status"
fi

# Gatekeeper
GK=$(spctl --status 2>/dev/null || true)
if echo "$GK" | grep -q "assessments enabled"; then
  row "Gatekeeper" "$PASS Enabled"
else
  row "Gatekeeper" "$WARN Disabled — reduced security"
  flag_warning
fi

# Secure Boot (Apple Silicon — always hardware-enforced, but check policy)
if [[ "$HAS_ROOT" == true ]]; then
  BOOT_POLICY=$(bputil -d 2>/dev/null | grep -i "security" | head -3 || true)
  if [[ -n "$BOOT_POLICY" ]]; then
    row "Boot Security Policy" "$INFO ${BOOT_POLICY}"
  fi
fi

# FileVault
FV=$(fdesetup status 2>/dev/null | grep -oE "On|Off" || true)
if [[ "$FV" == "On" ]]; then
  row "FileVault (Encryption)" "$PASS On"
else
  row "FileVault (Encryption)" "$INFO Off — enable after purchase (System Settings → Privacy & Security)"
fi

# macOS version age check
MAJOR=$(echo "$MACOS" | cut -d. -f1)
MINOR=$(echo "$MACOS" | cut -d. -f2)
if (( MAJOR >= 14 )); then
  row "macOS (Sequoia/Sonoma)" "$PASS Up to date (${MACOS})"
elif (( MAJOR == 13 )); then
  row "macOS (Ventura)" "$PASS Recent (${MACOS})"
elif (( MAJOR == 12 )); then
  row "macOS (Monterey)" "$WARN Older — update recommended"
  flag_warning
else
  row "macOS Version" "$FAIL Very old (${MACOS}) — update immediately after purchase"
  flag_issue
fi

# ════════════════════════════════════════════════════════════
section "9 · THERMALS & UPTIME"

UPTIME=$(uptime | sed 's/.*up //' | sed 's/,  .*//')
row "System Uptime" "${UPTIME}"

# Temperature via powermetrics (needs root)
if [[ "$HAS_ROOT" == true ]]; then
  echo -e "  ${DIM}Sampling thermals for 3 seconds…${RST}"
  TEMPS=$(sudo powermetrics -n 1 -i 3000 --samplers smc 2>/dev/null | grep -E "CPU die temperature|GPU die temperature|NAND.*temp|Fan" || true)
  if [[ -n "$TEMPS" ]]; then
    while IFS= read -r line; do
      row "  ${line%%:*}" "${line##*: }"
    done <<< "$TEMPS"
    CPU_TEMP=$(echo "$TEMPS" | grep "CPU die" | grep -oE '[0-9]+\.[0-9]+' | head -1)
    if [[ -n "$CPU_TEMP" ]]; then
      CPU_INT=${CPU_TEMP%.*}
      if   (( CPU_INT < 50 )); then row "CPU Temp Assessment" "$PASS Normal (${CPU_TEMP}°C)"
      elif (( CPU_INT < 75 )); then row "CPU Temp Assessment" "$PASS Acceptable under load (${CPU_TEMP}°C)"
      elif (( CPU_INT < 90 )); then row "CPU Temp Assessment" "$WARN Warm (${CPU_TEMP}°C) — test under load"
                                     flag_warning
      else                           row "CPU Temp Assessment" "$FAIL Hot (${CPU_TEMP}°C) — possible thermal paste or blockage issue"
                                     flag_issue
      fi
    fi
  else
    row "Thermal Data" "$INFO Could not sample (run with sudo for thermals)"
  fi
else
  row "Thermal Data" "$INFO Re-run with sudo for live temperature readings"
fi

# ════════════════════════════════════════════════════════════
section "10 · DISPLAY & GPU"

DISP=$(system_profiler SPDisplaysDataType 2>/dev/null)
DISP_NAME=$(echo "$DISP" | awk -F': ' '/Display Type|Chipset Model/{print $2}' | head -1 | xargs)
DISP_RES=$(echo "$DISP" | awk -F': ' '/Resolution/{print $2}' | head -1 | xargs)
RETINA=$(echo "$DISP" | grep -i "Retina\|HiDPI" || true)

row "Display" "${DISP_NAME:-Built-in Retina}"
row "Resolution" "${DISP_RES:-N/A}"
if [[ -n "$RETINA" ]]; then
  row "Retina/HiDPI" "$PASS Confirmed"
else
  row "Retina/HiDPI" "$INFO Could not confirm — verify visually"
fi

METAL=$(echo "$DISP" | grep -i "Metal" | head -1 | xargs || true)
row "Metal (GPU API)" "${METAL:-N/A}"

# Check for dead pixels / burn-in reminder
echo -e "  ${DIM}→ Manually check for dead pixels: open a solid white + solid black fullscreen image${RST}"
echo -e "  ${DIM}→ Check for burn-in: open a solid grey image and look for ghosting${RST}"

# ════════════════════════════════════════════════════════════
section "11 · PORTS & PERIPHERALS"

echo -e "  ${DIM}Manual checklist — test each of these yourself:${RST}"
echo
printf "  ${DIM}%-40s %s${RST}\n" "Test" "Expected"
printf "  ${DIM}%-40s %s${RST}\n" "----" "--------"
printf "  %-40s %s\n" "Both USB-C / Thunderbolt 4 ports" "Power + data + display out"
printf "  %-40s %s\n" "MagSafe 3 charging port" "LED lights amber/green"
printf "  %-40s %s\n" "HDMI 2.0 port" "External display works"
printf "  %-40s %s\n" "SD card slot" "Card mounts on desktop"
printf "  %-40s %s\n" "3.5mm headphone jack" "Audio plays through headphones"
printf "  %-40s %s\n" "Keyboard — all keys" "No sticking, no double-presses"
printf "  %-40s %s\n" "Touch ID" "Registers fingerprint"
printf "  %-40s %s\n" "Trackpad click + force-click" "Both click types work"
printf "  %-40s %s\n" "Speakers stereo" "Both sides play audio"

# ════════════════════════════════════════════════════════════
section "12 · COVERAGE & WARRANTY"

echo -e "  Serial: ${BLD}${SERIAL}${RST}"
echo -e "  ${DIM}Verify Apple warranty / AppleCare at:${RST}"
echo -e "  ${BLD}  https://checkcoverage.apple.com${RST}"
echo
echo -e "  ${DIM}Verify the device is NOT activation-locked / blacklisted:${RST}"
echo -e "  ${BLD}  https://www.icloud.com/activationlock${RST}  (requires seller's Apple ID)"
echo
echo -e "  ${DIM}Check if it was reported lost or stolen (IMEI/serial registries):${RST}"
echo -e "  ${BLD}  https://checkmend.com  |  https://swappie.com/check${RST}"

# ════════════════════════════════════════════════════════════
section "SUMMARY"

if   (( ISSUES == 0 && WARNINGS == 0 )); then
  echo -e "  ${GRN}${BLD}🎉 ALL CHECKS PASSED — Looks like a clean Mac!${RST}"
  echo -e "  ${DIM}Still do the manual checks in section 11 and verify the serial above.${RST}"
elif (( ISSUES == 0 )); then
  echo -e "  ${YEL}${BLD}⚠  ${WARNINGS} warning(s) found — review the items above.${RST}"
  echo -e "  ${DIM}Warnings are negotiation points, not dealbreakers.${RST}"
else
  echo -e "  ${RED}${BLD}✖  ${ISSUES} critical issue(s) and ${WARNINGS} warning(s) found.${RST}"
  echo -e "  ${RED}  Critical issues (✖) are potential dealbreakers — don't buy until resolved.${RST}"
fi

echo
echo -e "${DIM}  Run with sudo for complete data: sudo bash <(curl -fsSL https://YOUR_URL/check.sh)${RST}"
echo
