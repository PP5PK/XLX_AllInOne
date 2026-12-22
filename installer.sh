#!/bin/bash
# A tool to install XLX, your own D-Star Reflector.
# For more information, please visit https://xlxbbs.epf.lu/
# Created by Daniel K., PP5PK.

# Enable strict error handling
# -e  : exit immediately on any command returning non-zero
# -o pipefail : pipeline exit code reflects the first failed command
set -euo pipefail
IFS=$'\n\t'

#  INITIAL CHECKS
#  1. Check if running as root, with automatic relaunch
if [ "$(id -u)" -ne 0 ]; then
    echo "This script is not being run as root."
    read -r -p "Do you want to relaunch with sudo? (y/n) " answer

    answer=${answer:-y}
    case "$answer" in
        y|Y|yes|YES)
            echo "Relaunching with sudo..."
            exec sudo bash "$0" "$@"
            ;;
        *)
            echo "Operation cancelled by user."
            exit 1
            ;;
    esac
fi

#  2. Redirect all output to the log and keep it in the terminal
XLXINS=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
LOGDIR="/var/log/xlx_allinone"
if ! mkdir -p "$LOGDIR"; then
    echo "ERROR: Failed to create log directory at $LOGDIR"
    exit 1
fi
LOGFILE="$LOGDIR/install_$(date +%F_%H-%M-%S).log"
exec > >(tee -a "$LOGFILE") 2>&1

#  3. Internet check (retry up to 3 times for reliability)
PING_SUCCESS=0
for i in {1..3}; do
    if ping -c 1 -W 2 google.com &>/dev/null; then
        PING_SUCCESS=1
        break
    fi
    sleep 1
done

if [ "$PING_SUCCESS" -eq 0 ]; then
    echo "Unable to proceed, no internet connection detected. Please check your network."
    exit 1
fi

#  4. Check if curl and pv are installed (for public IP detection and visual info)
if ! command -v curl >/dev/null 2>&1; then
    echo "curl is not installed. Installing..."
    apt install -y -qq curl >/dev/null 2>&1 || {
        echo "Error: Failed to install curl. Please run: apt install curl"
        exit 1
    }
    echo "curl installed successfully."
fi
if ! command -v pv >/dev/null 2>&1; then
    echo "pv is not installed. Installing..."
    apt install -y -qq pv >/dev/null 2>&1 || {
        echo "Error: Failed to install pv. Please run: apt install pv"
        exit 1
    }
    echo "pv installed successfully."
fi

#  5. Bash version check
if [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
    echo "ERROR: Bash 4.0 or higher is required."
    exit 1
fi

#  6. Distro check
if [ ! -e "/etc/debian_version" ]; then
    echo "This script has only been tested on Debian-based distributions."
    read -r -p "Do you want to continue anyway? (Y/N) " answer
    [[ "$answer" =~ ^[yY](es)?$ ]] || { echo "Execution cancelled."; exit 1; }
fi

#  7. Set the fixed character limit
MAX_WIDTH=100
cols=$(tput cols 2>/dev/null || echo "$MAX_WIDTH")
width=$(( cols < MAX_WIDTH ? cols : MAX_WIDTH ))

#  8. Function to create different types of lines adjusted to length
line_type1() {
    printf '%*s\n' "$width" '' | tr ' ' '_'
}
line_type2() {
    printf '%*s\n' "$width" '' | tr ' ' '='
}
line_type3() {
    printf '%*s\n' "$width" '' | tr ' ' ':'
}

#  9. Function to display text with adjusted line breaks
print_wrapped() {
    echo "$1" | fold -s -w "$width"
}

SEPQUE="_-_-_-_-_-_-_-_-_-_-_-_-_-_-_-_-_-_-_-_-_"

#  10. Parameter definition
SRCDIR="$XLXINS/src"
# First non-loopback IPv4 address: xlxd does not listen on IPv6
HOMEIP=$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9]+(\.[0-9]+){3}$' | grep -v '^127\.' | head -n1 || true)
HOMEIP=${HOMEIP:-127.0.0.1}
PUBLIP=$(curl -m 5 -s -f https://v4.ident.me || curl -m 5 -s -f https://api4.ipify.org || true)
if [ -z "$PUBLIP" ]; then
    echo "Warning: Could not determine public IP address"
    PUBLIP="0.0.0.0"
fi
NETACT=$(ip -o addr show up | awk '{print $2}' | grep -v lo | head -n1 || true)
INFREF="https://xlxbbs.epf.lu/"
XLXREP="https://github.com/PP5PK/XLX_Reflector.git"
XLXECO="https://github.com/PP5PK/XLXEcho.git"
XLXAMB="https://github.com/PP5PK/SoftAMBE.git"
XLXDSH="https://github.com/PP5PK/XLX_Dark_Dashboard.git"
# Tested commit of each repository. Syncing a fork with its upstream does not
# change what gets installed until the commit is updated here. To try another
# commit, tag or branch: sudo env XLXREP_REF=master bash installer.sh
XLXREP_REF="${XLXREP_REF:-5428e412f15df6c4a3d6504069d94526f66ccd42}"  # xlxd 2.7.2
XLXECO_REF="${XLXECO_REF:-daeb981af9e8ad93ca79cfd50bc1671a67f25102}"
XLXAMB_REF="${XLXAMB_REF:-2f0a8e744645b51c1749a39c8a4ee581fef1f20a}"  # 0.1.0
XLXDSH_REF="${XLXDSH_REF:-a74927f3e96914d902cf96ee7e69a8c56932cf36}"  # 3.2.1
DMRURL="http://xlxapi.rlx.lu/api/exportdmr.php"
WEBDIR="/var/www/html/xlxd"
# Standard xlxd folder: programs, settings and data. Other tools expect it here
XLXDIR="/xlxd"
XLXINI="$XLXDIR/xlxd.ini"
ACCEPT="| [ENTER] to accept..."
SSL_OK=0
INSTALL_AMBED="N"
AMBED_STREAMS=0
AMBEDDIR="/ambed"
DEPAPP=(
git
wget
python3-certbot-apache
build-essential
php
php-mbstring
php-sqlite3
php-curl
php-xml
sqlite3
vnstat
)

#  11. Color palette
NC='\033[0m'
BLUE='\033[38;5;39m'
BLUE_BRIGHT='\033[1;34m'
GREEN='\033[38;5;46m'
YELLOW='\033[38;5;226m'
ORANGE='\033[38;5;208m'
RED='\033[38;5;196m'
RED_DARK='\033[38;5;124m'
GRAY='\033[38;5;250m'

#  12. Unicode icons
ICON_OK="✔"
ICON_ERR="✖"
ICON_WARN="(⚠)"
ICON_INFO="(ℹ)"
ICON_FATAL="(‼)"
ICON_NOTE="🛈"

#  13. Functions to display text with adjusted line breaks and colors
print_blue() { echo -e "${BLUE}$(echo "$1" | fold -s -w "$width")${NC}"; }
print_blueb() { echo -e "${BLUE_BRIGHT}$(echo "$1" | fold -s -w "$width")${NC}"; }
print_green() { echo -e "${GREEN}$(echo "$1" | fold -s -w "$width")${NC}"; }
print_yellow() { echo -e "${YELLOW}$(echo "$1" | fold -s -w "$width")${NC}"; }
print_orange() { echo -e "${ORANGE}$(echo "$1" | fold -s -w "$width")${NC}"; }
print_red() { echo -e "${RED}$(echo "$1" | fold -s -w "$width")${NC}"; }
print_redd() { echo -e "${RED_DARK}$(echo "$1" | fold -s -w "$width")${NC}"; }
print_gray() { echo -e "${GRAY}$(echo "$1" | fold -s -w "$width")${NC}"; }
center_wrap_color() {
    local color="$1"
    local text="$2"
    local wrapped_lines
    IFS=$'\n' read -rd '' -a wrapped_lines <<<"$(echo "$text" | fold -s -w "$width")" || true
    for line in "${wrapped_lines[@]}"; do
        local line_length=${#line}
        local padding=$(( (width - line_length) / 2 ))
        printf "%b%*s%s%b\n" "$color" "$padding" "" "$line" "$NC"
    done
}

#  14. Helper functions for error handling and sed escaping
# Information
msg_info() {
    print_blue "$ICON_INFO $1"
}
# Success
msg_success() {
    print_green "$ICON_OK $1"
}
# Warning
msg_warn() {
    print_yellow "$ICON_WARN $1"
}
# Caution
msg_caution() {
    print_orange "$ICON_INFO $1"
}
# Error
msg_error() {
    print_red "$ICON_ERR $1"
}
# Technical note
msg_note() {
    print_gray "$ICON_NOTE $1"
}
# Fatal message!!!
msg_fatal() {
    print_redd "$ICON_FATAL $1"
}
error_exit() {
    print_redd "$ICON_FATAL ERROR: $1"
    exit 1
}

#  15. Escape special characters for use in sed replacement strings
escape_sed() {
    printf '%s\n' "$1" | sed 's/[\/&|\\]/\\&/g'
}

#  Download one exact commit, tag or branch of a repository
clone_ref() {
    local url="$1" ref="$2" dir="$3"
    if [ -e "$dir" ]; then
        error_exit "$dir already exists. Remove it or run scripts/uninstaller.sh first."
    fi
    git init -q "$dir" \
        && git -C "$dir" remote add origin "$url" \
        && git -C "$dir" fetch -q --depth 1 origin "$ref" \
        && git -C "$dir" checkout -q --detach FETCH_HEAD \
        || error_exit "Failed to download $url ($ref)"
    echo "$(basename "$url" .git): $(git -C "$dir" rev-parse --short HEAD)"
}

#  Apply a file of patches/ to a downloaded repository
apply_patch() {
    git -C "$1" apply --whitespace=nowarn "$XLXINS/patches/$2" \
        || error_exit "$2 does not apply to $1. Use the pinned commits in installer.sh, or answer N to question 17."
}

#  Set KEY=value inside [Section] of an .ini file. The same key can exist in
#  several sections (AUTOLINK_MODULE), so a plain sed is not enough. A commented
#  "#KEY=" is enabled, and a missing key is added at the end of its section.
set_ini() {
    local file="$1" section="$2" key="$3" value="$4" tmp
    tmp=$(mktemp) || error_exit "Failed to create a temporary file"
    if ! INI_VALUE="$value" awk -v section="$section" -v key="$key" '
        function flush_blank() { printf "%s", blank; blank = "" }
        function add_missing() {
            if (inside && !done) { print key "=" ENVIRON["INI_VALUE"]; done = 1 }
        }
        /^[[:space:]]*\[/ {
            add_missing(); flush_blank()
            name = $0; gsub(/^[[:space:]]*\[|\].*$/, "", name)
            inside = (name == section)
            if (inside) found = 1
            print; next
        }
        /^[[:space:]]*$/ { blank = blank $0 "\n"; next }
        {
            flush_blank()
            if (inside && !done && $0 ~ ("^#?" key "[[:space:]]*=")) {
                print key "=" ENVIRON["INI_VALUE"]; done = 1; next
            }
            print
        }
        END { add_missing(); flush_blank(); exit !found }
    ' "$file" > "$tmp"; then
        rm -f "$tmp"
        error_exit "Section [$section] not found in $file"
    fi
    # cat keeps the owner and mode of the original file
    cat "$tmp" > "$file" || error_exit "Failed to write $file"
    rm -f "$tmp"
}

#  16. Utility: validate module against MODQTD
is_module_valid() {
    local module="$1"

    [[ "$module" =~ ^[A-Z]$ ]] || return 1

    local index=$(( $(printf "%d" "'$module") - 65 ))
    (( index >= 0 && index < MODQTD ))
}

#  17. Universal input reader — typing 'x' at any prompt aborts the installation cleanly.
#       Replaces all printf "> " + read -r pairs in question functions.
read_or_abort() {
    local _var="$1"
    printf "> "
    IFS= read -r "$_var" || true
    local _val="${!_var:-}"
    if [[ "${_val,,}" == "x" ]]; then
        echo ""
        line_type1
        echo ""
        print_yellow "Installation cancelled by user. No changes were made to the system."
        echo ""
        line_type1
        echo ""
        exit 0
    fi
}

#  18. Check for existing installs
if [ -e "$XLXDIR/xlxd" ]; then
    echo ""
    line_type2
    echo ""
    center_wrap_color $RED "XLXD IS ALREADY INSTALLED!"
    echo ""
    print_wrapped "An existing XLX installation was detected. It must be removed before installing again."
    echo ""

    while true; do
        print_yellow "Would you like to run the uninstaller now? (YES/NO)"
        printf "> "
        read -r UNINST_CONFIRM
        UNINST_CONFIRM=$(echo "$UNINST_CONFIRM" | tr '[:lower:]' '[:upper:]')
        if [[ "$UNINST_CONFIRM" == "YES" || "$UNINST_CONFIRM" == "NO" ]]; then
            break
        fi
        print_orange "Please enter YES or NO."
    done

    if [ "$UNINST_CONFIRM" == "NO" ]; then
        print_wrapped "Please run the uninstaller manually before continuing: bash scripts/uninstaller.sh"
        echo ""
        line_type2
        echo ""
        exit 1
    fi

    # Locate the uninstaller
    UNINSTALLER="$XLXINS/scripts/uninstaller.sh"
    if [ ! -f "$UNINSTALLER" ]; then
        echo ""
        print_redd "Uninstaller not found at: $UNINSTALLER"
        print_wrapped "Please run it manually before continuing."
        echo ""
        line_type2
        echo ""
        exit 1
    fi

    echo ""
    line_type2
    print_yellow "Launching uninstaller..."
    line_type2
    echo ""

    # Run uninstaller — if is used to prevent set -e from aborting on non-zero exit
    if ! bash "$UNINSTALLER"; then
        echo ""
        print_redd "The uninstaller exited with an error or was aborted by the user."
        print_wrapped "Please check the state of the system and try again."
        echo ""
        line_type2
        echo ""
        exit 1
    fi

    # Verify the uninstallation was actually completed
    if [ -e "$XLXDIR/xlxd" ]; then
        echo ""
        print_redd "Uninstallation does not appear to be complete — $XLXDIR/xlxd still exists."
        print_wrapped "Please remove the existing installation manually and try again."
        echo ""
        line_type2
        echo ""
        exit 1
    fi

    echo ""
    line_type2
    echo ""
    center_wrap_color $GREEN "Uninstallation completed successfully!"
    echo ""

    while true; do
        print_yellow "Do you want to proceed with a fresh installation now? (YES/NO)"
        printf "> "
        read -r PROCEED_CONFIRM
        PROCEED_CONFIRM=$(echo "$PROCEED_CONFIRM" | tr '[:lower:]' '[:upper:]')
        if [[ "$PROCEED_CONFIRM" == "YES" || "$PROCEED_CONFIRM" == "NO" ]]; then
            break
        fi
        print_orange "Please enter YES or NO."
    done

    if [ "$PROCEED_CONFIRM" == "NO" ]; then
        print_yellow "Installation cancelled by user. Run the installer again whenever you are ready."
        echo ""
        line_type2
        echo ""
        exit 0
    fi

    echo ""
    print_green "✔ Proceeding with fresh installation..."
    echo ""
    line_type2
    echo ""
fi

#  19. Resolve timezone from user input, checking only real system timezones
resolve_timezone() {
    local input="$1"
    local input_upper input_lower match

    input_upper=$(echo "$input" | tr '[:lower:]' '[:upper:]')
    input_lower=$(echo "$input" | tr '[:upper:]' '[:lower:]')

    # 1) Case-insensitive match against the official system list
    match=$(timedatectl list-timezones | grep -iFx "$input" 2>/dev/null || true)
    [[ -n "$match" ]] && { echo "$match"; return 0; }

    match=$(timedatectl list-timezones | grep -iFx "$input_upper" 2>/dev/null || true)
    [[ -n "$match" ]] && { echo "$match"; return 0; }

    match=$(timedatectl list-timezones | grep -iFx "$input_lower" 2>/dev/null || true)
    [[ -n "$match" ]] && { echo "$match"; return 0; }

    # 2) GMT±X – validate only if it exists in tzdata
    if [[ "$input_upper" =~ ^GMT([+-]?)([0-9]{1,2})$ ]]; then
        local sign="${BASH_REMATCH[1]}"
        local num="${BASH_REMATCH[2]}"
        local candidate

        # POSIX inverted GMT logic — do NOT modify
        if [[ "$sign" == "-" ]]; then
            candidate="Etc/GMT+${num}"
        elif [[ "$sign" == "+" ]]; then
            candidate="Etc/GMT-${num}"
        else
            candidate="Etc/GMT"
        fi

        if [[ -f "/usr/share/zoneinfo/$candidate" ]]; then
            echo "$candidate"
            return 0
        fi
    fi
    echo ""
    return 1
}

#  20. Start of data collection
clear
line_type3
echo ""
center_wrap_color $GREEN "XLX MULTIPROTOCOL AMATEUR RADIO REFLECTOR INSTALLER PROGRAM"
echo ""
center_wrap_color $GREEN "Next, you will be asked some questions. Answer with the requested information or, if applicable, to accept the suggested value, press [ENTER]"
echo ""
center_wrap_color $ORANGE "[*] At any prompt, type X and press [ENTER] to cancel the installation."
echo ""
line_type3
echo ""
center_wrap_color $BLUE_BRIGHT "$ICON_INFO REFLECTOR DATA INPUT"
center_wrap_color $BLUE "========================"
echo ""
echo ""

#  21. Questions begin...
question_01() {
    print_red "$ICON_WARN Mandatory"
    print_wrapped "01. XLX Reflector ID, 3 alphanumeric characters. (e.g., 300, US1, BRA)"
    while true; do
        read_or_abort XRFDIGIT
        XRFDIGIT=$(echo "$XRFDIGIT" | tr '[:lower:]' '[:upper:]')
        if [[ "$XRFDIGIT" =~ ^[A-Z0-9]{3}$ ]]; then
            break
        fi
        msg_caution "Invalid ID. Must be exactly 3 characters (A-Z and/or 0-9). Try again!"
    done

    XRFNUM="XLX$XRFDIGIT"
    print_yellow "Using: $XRFNUM"
}

question_02() {
    echo ""
    echo "$SEPQUE"
    echo ""
    print_red "$ICON_WARN Mandatory"
    print_wrapped "02. Dashboard FQDN (fully qualified domain name). (e.g., xlxbra.net)"
    while true; do
        read_or_abort XLXDOMAIN
        XLXDOMAIN=$(echo "$XLXDOMAIN" | tr '[:upper:]' '[:lower:]')
        if [[ "$XLXDOMAIN" =~ ^([a-z0-9-]+\.)+[a-z]{2,}$ ]]; then
            break
        fi
        msg_caution "Invalid domain. Must be a valid FQDN (e.g., xlx.example.com)."
    done
    print_yellow "Using: $XLXDOMAIN"
}

question_03() {
    echo ""
    echo "$SEPQUE"
    echo ""
    print_red "$ICON_WARN Mandatory"
    print_wrapped "03. Sysop e-mail address"
    while true; do
        read_or_abort EMAIL
        EMAIL=$(echo "$EMAIL" | tr '[:upper:]' '[:lower:]')
        if [[ "$EMAIL" =~ ^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$ ]]; then
            break
        fi
        msg_caution "Invalid email format. (e.g., user@domain.com)."
    done
    print_yellow "Using: $EMAIL"
}

question_04() {
    echo ""
    echo "$SEPQUE"
    echo ""
    print_red "$ICON_WARN Mandatory"
    print_wrapped "04. Sysop callsign. Only letters and numbers allowed, max 6 characters."
    while true; do
        read_or_abort CALLSIGN
        CALLSIGN=$(echo "$CALLSIGN" | tr '[:lower:]' '[:upper:]')
        if [[ "$CALLSIGN" =~ ^[A-Z0-9]{3,6}$ ]]; then
            break
        fi
        msg_caution "Invalid callsign. Use only letters and numbers, 3 - 6 characters."
    done
    print_yellow "Using: $CALLSIGN"
}

question_05() {
    echo ""
    echo "$SEPQUE"
    echo ""
    print_red "$ICON_WARN Mandatory"
    print_wrapped "05. What's the country of the Reflector?"
    while true; do
        read_or_abort COUNTRY
        if [ -z "$COUNTRY" ]; then
            msg_caution "This field is mandatory and cannot be empty. Try again!"
        else
            break
        fi
    done
    print_yellow "Using: $COUNTRY"
}

question_06() {
    echo ""
    echo "$SEPQUE"
    # Detect current server timezone
    AUTO_TZ=$(timedatectl show --property=Timezone --value 2>/dev/null || true)

    OFFSET=$(date +%z)
    SIGN=${OFFSET:0:1}
    HH=${OFFSET:1:2}
    MM=${OFFSET:3:2}
    FRIENDLY_OFFSET="UTC${SIGN}${HH}:${MM}"
    echo ""
    print_red "$ICON_WARN Mandatory"
    if [[ -n "$AUTO_TZ" ]]; then
        print_wrapped "06. Local timezone. Detected: $AUTO_TZ ($FRIENDLY_OFFSET)"
        print_gray "Press ENTER to keep it or type another timezone."
    else
        print_wrapped "06. What is the local timezone? (e.g., America/Sao_Paulo, UTC, GMT-3)"
    fi

    # Interactive timezone selection
    while true; do
        read_or_abort USER_TZ

        # CASE 1 — USER PRESSED ENTER (KEEP DETECTED TIMEZONE)
        if [[ -z "$USER_TZ" && -n "$AUTO_TZ" ]]; then
            TIMEZONE="$AUTO_TZ"
            TIMEZONE_USE_SYSTEM=1

            # Resolve tzdata link
            ZONEFILE=$(readlink -f "/usr/share/zoneinfo/$TIMEZONE" || true)
            REAL_OFFSET=$(TZ="$ZONEFILE" date +%z)

            # Prepare display offset
            SIGN=${REAL_OFFSET:0:1}
            HH=${REAL_OFFSET:1:2}
            MM=${REAL_OFFSET:3:2}

            # If UTC+00:00 → hide offset
            if [[ "$REAL_OFFSET" == "+0000" ]]; then
                FINAL_DISPLAY="$TIMEZONE"
            else
                FINAL_DISPLAY="$TIMEZONE (UTC${SIGN}${HH}:${MM})"
            fi

            # No confirmation needed
            break
        fi

        # CASE 2 — USER ENTERED A CUSTOM TIMEZONE
        TZ_RESOLVED=$(resolve_timezone "$USER_TZ" || true)

        if [[ -z "$TZ_RESOLVED" ]]; then
            msg_caution "Invalid timezone. Please try again."
            continue
        fi

        TIMEZONE="$TZ_RESOLVED"
        TIMEZONE_USE_SYSTEM=0

        # Resolve tzdata link
        ZONEFILE=$(readlink -f "/usr/share/zoneinfo/$TIMEZONE" 2>/dev/null || true)
        if [ -z "$ZONEFILE" ] || [ ! -f "$ZONEFILE" ]; then
            msg_warn "Warning: Timezone file not found. Using system default."
            TIMEZONE="$AUTO_TZ"
            ZONEFILE=$(readlink -f "/usr/share/zoneinfo/$TIMEZONE" || true)
        fi

        REAL_OFFSET=$(TZ="$ZONEFILE" date +%z)

        # Prepare offset
        SIGN=${REAL_OFFSET:0:1}
        HH=${REAL_OFFSET:1:2}
        MM=${REAL_OFFSET:3:2}
        DISPLAY_OFFSET="UTC${SIGN}${HH}:${MM}"

        # If UTC+00:00 → hide offset
        if [[ "$REAL_OFFSET" == "+0000" ]]; then
            FINAL_DISPLAY="$TIMEZONE"
        else
            FINAL_DISPLAY="$TIMEZONE ($DISPLAY_OFFSET)"
        fi

        # Confirmation prompt (ONLY for custom TZ)
        print_yellow "Selected timezone: $FINAL_DISPLAY"

        # Inverted GMT warning
        if [[ "$TIMEZONE" =~ ^Etc/GMT ]]; then
            print_orange "$ICON_NOTE IMPORTANT: Linux POSIX GMT zones use inverted sign notation."
            print_orange "In your case, $TIMEZONE (inverted) corresponds to $DISPLAY_OFFSET (real)."
        fi

        print_yellow "Confirm this timezone? (Y/N, ENTER = Y)"
        read_or_abort CONFIRM_TZ
        CONFIRM_TZ=$(echo "$CONFIRM_TZ" | tr '[:lower:]' '[:upper:]')

        # Default = Y
        if [[ -z "$CONFIRM_TZ" || "$CONFIRM_TZ" == "Y" ]]; then
            break
        fi

        print_yellow "Please inform your timezone or press ENTER to accept detected."
    done

    # Final output
    print_yellow "Using: $FINAL_DISPLAY"
}

question_07() {
    echo ""
    echo "$SEPQUE"
    echo ""
    COMMENT_DEFAULT="$XRFNUM Multiprotocol Reflector by $CALLSIGN, info: $EMAIL"
    print_wrapped "07. Comment to XLX Reflectors list."
    print_gray "Suggested: \"$COMMENT_DEFAULT\" $ACCEPT"
    while true; do
        read_or_abort COMMENT
        COMMENT=${COMMENT:-"$COMMENT_DEFAULT"}

        if [ ${#COMMENT} -le 100 ]; then
            break
        else
            msg_caution "Comment must be max 100 characters. Please try again!"
        fi
    done
    print_yellow "Using: $COMMENT"
}

question_08() {
    echo ""
    echo "$SEPQUE"
    echo ""
    HEADER_DEFAULT="$XRFNUM by $CALLSIGN"
    print_wrapped "08. Custom text for the dashboard tab. (max 25 characters)"
    print_gray "Suggested: \"$HEADER_DEFAULT\" $ACCEPT"
    while true; do
        read_or_abort HEADER
        HEADER=${HEADER:-"$HEADER_DEFAULT"}

        if [ ${#HEADER} -le 25 ]; then
            break
        else
            msg_caution "Tab page text must be max 25 characters. Please try again!"
        fi
    done
    print_yellow "Using: $HEADER"
}

question_09() {
    echo ""
    echo "$SEPQUE"
    echo ""
    FOOTER_DEFAULT="Provided by $CALLSIGN, info: $EMAIL"
    print_wrapped "09. Custom text on footer of the dashboard webpage."
    print_gray "Suggested: \"$FOOTER_DEFAULT\" $ACCEPT"
    while true; do
        read_or_abort FOOTER
        FOOTER=${FOOTER:-"$FOOTER_DEFAULT"}

        if [ ${#FOOTER} -le 50 ]; then
            break
        else
            msg_caution "Footer must be max 50 characters. Please try again!"
        fi
    done
    print_yellow "Using: $FOOTER"
}

question_10() {
    echo ""
    echo "$SEPQUE"
    echo ""
    print_wrapped "10. Create an SSL certificate (https) for the dashboard webpage? (Y/N)"
    print_gray "Suggested: Y $ACCEPT"
    while true; do
        read_or_abort INSTALL_SSL
        INSTALL_SSL=$(echo "${INSTALL_SSL:-Y}" | tr '[:lower:]' '[:upper:]')
        if [[ "$INSTALL_SSL" == "Y" || "$INSTALL_SSL" == "N" ]]; then
            break
        else
            msg_caution "Please enter 'Y' or 'N'."
        fi
    done
    print_yellow "Using: $INSTALL_SSL"
}

question_11() {
    echo ""
    echo "$SEPQUE"
    echo ""
    print_wrapped "11. Install Echo Test on module E? (Y/N)"
    print_gray "Suggested: Y $ACCEPT"
    while true; do
        read_or_abort INSTALL_ECHO
        INSTALL_ECHO=$(echo "${INSTALL_ECHO:-Y}" | tr '[:lower:]' '[:upper:]')
        if [[ "$INSTALL_ECHO" == "Y" || "$INSTALL_ECHO" == "N" ]]; then
            break
        else
            msg_caution "Please enter 'Y' or 'N'."
        fi
    done
    print_yellow "Using: $INSTALL_ECHO"
}

question_12() {
    echo ""
    echo "$SEPQUE"
    echo ""
    MIN_MODULES=1
    if [ "$INSTALL_ECHO" == "Y" ]; then
        MIN_MODULES=5
    fi
    print_wrapped "12. Number of active modules for the DStar Reflector. ($MIN_MODULES - 26)"
    print_gray "Suggested: 5 $ACCEPT"
    while true; do
        read_or_abort MODQTD
        MODQTD=${MODQTD:-5}
        if [[ "$MODQTD" =~ ^[0-9]+$ && "$MODQTD" -ge "$MIN_MODULES" && "$MODQTD" -le 26 ]]; then
            break
        else
            msg_caution "Must be a number between $MIN_MODULES and 26. Try again!"
        fi
    done
    print_yellow "Using: $MODQTD"
}

question_13() {
    echo ""
    echo "$SEPQUE"
    echo ""
    print_wrapped "13. YSF Reflector UDP port number. (1-65535)"
    print_gray "Suggested: 42000 $ACCEPT"
    while true; do
        read_or_abort YSFPORT
        YSFPORT=${YSFPORT:-42000}

        # Numeric Validation
        if [[ ! "$YSFPORT" =~ ^[0-9]+$ || "$YSFPORT" -lt 1 || "$YSFPORT" -gt 65535 ]]; then
            msg_caution "Must be a number between 1 and 65535. Try again!"
            continue
        fi

        # Check if port is in use.
        if ss -H -tuln "sport = :$YSFPORT" 2>/dev/null | grep -q .; then
            msg_warn "Warning: Port $YSFPORT appears to be in use."

            while true; do
                print_gray "Do you want to continue anyway? (Y/N)"
                read_or_abort PORT_ANSWER
                PORT_ANSWER=$(echo "${PORT_ANSWER:-N}" | tr '[:lower:]' '[:upper:]')

                case "$PORT_ANSWER" in
                    Y)
                        break 2   # exit two loops
                        ;;
                    N)
                        print_gray "Please enter a different port, or [ENTER] to accept suggested."
                        break     # only exit the internal loop
                        ;;
                    *)
                        msg_caution "Please answer Y or N."
                        ;;
                esac
            done

            continue
        fi

        break
    done

    print_yellow "Using: $YSFPORT"
}

question_14() {
    echo ""
    echo "$SEPQUE"
    echo ""
    print_wrapped "14. YSF Wires-X frequency. In Hertz, 9 digits."
    print_gray "Suggested: 433125000 $ACCEPT"
    while true; do
        read_or_abort YSFFREQ
        YSFFREQ=${YSFFREQ:-433125000}
        if [[ "$YSFFREQ" =~ ^[0-9]{9}$ ]]; then
            break
        else
            msg_caution "Must be exactly 9 numeric digits (e.g., 433125000). Try again!"
        fi
    done
    print_yellow "Using: $YSFFREQ"
}

question_15() {
    echo ""
    echo "$SEPQUE"
    echo ""
    print_wrapped "15. Auto-link YSF to a module? (Y/N)"
    print_gray "Suggested: Y $ACCEPT"
    while true; do
        read_or_abort AUTOLINK_USER
        AUTOLINK_USER=$(echo "${AUTOLINK_USER:-Y}" | tr '[:lower:]' '[:upper:]')

        if [[ "$AUTOLINK_USER" == "Y" || "$AUTOLINK_USER" == "N" ]]; then
            break
        else
            msg_caution "Please enter 'Y' or 'N'."
        fi
    done

    # Conversion (Y/N → 1/0)
    if [ "$AUTOLINK_USER" == "Y" ]; then
        AUTOLINK=1
    else
        AUTOLINK=0
    fi

    print_yellow "Using: $AUTOLINK_USER"
}

question_16() {
    echo ""
    echo "$SEPQUE"
    echo ""

    if [[ "$AUTOLINK" -eq 1 ]]; then

        # Determine last valid module letter
        LAST_INDEX=$((MODQTD - 1))
        LAST_LETTER=$(printf "\\$(printf '%03o' $((65 + LAST_INDEX)))")

        # Determine smart suggestion
        if (( MODQTD >= 3 )); then
            SUGGESTED="C"
        elif (( MODQTD == 2 )); then
            SUGGESTED="B"
        else
            SUGGESTED="A"
        fi

        # Display choices
        if (( MODQTD <= 3 )); then
            printf -v LIST "%s " {A..Z}
            LIST=${LIST:0:$((MODQTD*2))}
            print_wrapped "16. Module to Auto-link YSF. (One of ${LIST% })"
        else
            print_wrapped "16. Module to Auto-link YSF. (Choose from A to $LAST_LETTER)"
        fi

        print_gray "Suggested: $SUGGESTED $ACCEPT"

        while true; do
            read_or_abort MODAUTO
            MODAUTO=${MODAUTO:-$SUGGESTED}
            MODAUTO=${MODAUTO^^}

            if is_module_valid "$MODAUTO"; then
                break
            fi

            if (( MODQTD <= 3 )); then
                msg_caution "Invalid entry. Valid modules are: ${LIST% }"
            else
                msg_caution "Invalid entry. Choose from A to $LAST_LETTER"
            fi
        done

        print_yellow "Using: $MODAUTO"
    fi
}

question_17() {
    echo ""
    echo "$SEPQUE"
    echo ""
    print_wrapped "17. Install the software transcoder (ambed)? D-Star, DMR, YSF, NXDN, M17 and P25 hear each other without a DVSI USB stick. (Y/N)"
    msg_caution "Uses the open source SoftAMBE vocoder. AMBE and AMBE+2 are DVSI technologies: Check the patent situation in your country before enabling it."
    print_gray "Suggested: Y $ACCEPT"
    while true; do
        read_or_abort INSTALL_AMBED
        INSTALL_AMBED=$(echo "${INSTALL_AMBED:-Y}" | tr '[:lower:]' '[:upper:]')
        if [[ "$INSTALL_AMBED" == "Y" || "$INSTALL_AMBED" == "N" ]]; then
            break
        else
            msg_caution "Please enter 'Y' or 'N'."
        fi
    done
    if [ "$INSTALL_AMBED" == "N" ]; then
        AMBED_STREAMS=0
    fi
    print_yellow "Using: $INSTALL_AMBED"
}

question_18() {
    echo ""
    echo "$SEPQUE"
    echo ""
    # D-Star to and from DMR takes well under 1% of a modern x86_64 core per
    # stream, M17 and P25 a few percent. More on a Raspberry Pi.
    local cores suggested
    cores=$(nproc 2>/dev/null || echo 1)
    suggested=$(( cores * 2 < 8 ? cores * 2 : 8 ))
    (( suggested < 1 )) && suggested=1
    print_wrapped "18. Number of simultaneous transcoded streams. (1-32)"
    print_gray "One stream per station talking at the same time, on any module. This machine has $cores CPU core(s)."
    print_gray "Suggested: $suggested $ACCEPT"
    while true; do
        read_or_abort AMBED_STREAMS
        AMBED_STREAMS=${AMBED_STREAMS:-$suggested}
        if [[ "$AMBED_STREAMS" =~ ^[0-9]+$ && "$AMBED_STREAMS" -ge 1 && "$AMBED_STREAMS" -le 32 ]]; then
            break
        else
            msg_caution "Must be a number between 1 and 32. Try again!"
        fi
    done
    print_yellow "Using: $AMBED_STREAMS"
    echo ""
}

collect_all_questions() {
    question_01
    question_02
    question_03
    question_04
    question_05
    question_06
    question_07
    question_08
    question_09
    question_10
    question_11
    question_12
    question_13
    question_14
    question_15

    # It only calls q16 if Auto-link is enabled.
    if [[ "$AUTOLINK" -eq 1 ]]; then
        question_16
    fi

    question_17
    # It only calls q18 if the software transcoder is enabled.
    if [[ "$INSTALL_AMBED" == "Y" ]]; then
        question_18
    fi
}

# Data input verification
review_settings() {
    line_type1
    echo ""
    center_wrap_color $ORANGE "$ICON_INFO PLEASE REVIEW YOUR SETTINGS:"
    center_wrap_color $YELLOW "================================"
    echo ""

    print_wrapped "01. Reflector ID:        $XRFNUM"
    print_wrapped "02. FQDN:                $XLXDOMAIN"
    print_wrapped "03. E-mail:              $EMAIL"
    print_wrapped "04. Callsign:            $CALLSIGN"
    print_wrapped "05. Country:             $COUNTRY"
    print_wrapped "06. Time Zone:           $FINAL_DISPLAY"
    print_wrapped "07. XLX list comment:    $COMMENT"
    print_wrapped "08. Tab page text:       $HEADER"
    print_wrapped "09. Dashboard footnote:  $FOOTER"
    print_wrapped "10. SSL certification:   $INSTALL_SSL"
    print_wrapped "11. Echo Test:           $INSTALL_ECHO"
    print_wrapped "12. Modules:             $MODQTD"
    print_wrapped "13. YSF UDP Port:        $YSFPORT"
    print_wrapped "14. YSF frequency:       $YSFFREQ"
    print_wrapped "15. YSF Auto-link:       $AUTOLINK_USER"

    if [[ "$AUTOLINK" -eq 1 ]]; then
        print_wrapped "16. YSF module:          $MODAUTO"
    fi
    print_wrapped "17. Soft transcoder:     $INSTALL_AMBED"
    if [[ "$INSTALL_AMBED" == "Y" ]]; then
        print_wrapped "18. Transcoded streams:  $AMBED_STREAMS"
    fi

    echo ""
}

collect_all_questions

while true; do

    review_settings

    print_yellow "Settings correct? Press [ENTER] to confirm, type a question number to edit it, or [X] to cancel the installation."
    printf "> "
    read -r CONFIRM
    CONFIRM=${CONFIRM:-YES}
    CONFIRM=$(echo "$CONFIRM" | tr '[:lower:]' '[:upper:]')

    if [[ "$CONFIRM" == "YES" ]]; then
        msg_success "Information verified, installation starting!"
        break
    fi

    if [[ "$CONFIRM" == "X" ]]; then
        echo ""
        msg_caution "Installation cancelled by user."
        exit 1
    fi

    case "$CONFIRM" in
            1) question_01 ;;
            2) question_02 ;;
            3) question_03 ;;
            4) question_04 ;;
            5) question_05 ;;
            6) question_06 ;;
            7) question_07 ;;
            8) question_08 ;;
            9) question_09 ;;
            10) question_10 ;;
            11)
                OLD_ECHO="$INSTALL_ECHO"
                question_11

                if [[ "$OLD_ECHO" == "N" && "$INSTALL_ECHO" == "Y" ]]; then
                    print_gray "Minimum modules changed. Please reconfigure question 12."
                    question_12
                fi
                if [[ "$OLD_ECHO" == "Y" && "$INSTALL_ECHO" == "N" ]]; then
                    print_gray "Echo Test removed. Module minimum is now 1."
                fi
                # If Auto-link is enabled, validate module
                if [[ "$AUTOLINK" -eq 1 && -n "${MODAUTO:-}" ]]; then
                    if ! is_module_valid "$MODAUTO"; then
                        echo ""
                        msg_caution "Selected YSF Auto-link module is no longer valid, choose another."
                        question_16
                    fi
                fi
                ;;
            12)
                question_12
                if [[ "$AUTOLINK" -eq 1 && -n "${MODAUTO:-}" ]]; then
                    if ! is_module_valid "$MODAUTO"; then
                        print_gray "Module range changed. Please reconfigure question 16."
                        question_16
                    fi
                fi
                ;;
            13) question_13 ;;
            14) question_14 ;;
            15)
                OLD_AUTOLINK="$AUTOLINK"
                question_15

                if [[ "$OLD_AUTOLINK" -eq 0 && "$AUTOLINK" -eq 1 ]]; then
                    question_16
                fi

                if [[ "$OLD_AUTOLINK" -eq 1 && "$AUTOLINK" -eq 0 ]]; then
                    unset MODAUTO
                fi
                ;;
            16)
                if [[ "$AUTOLINK" -eq 1 ]]; then
                    question_16
                else
                    msg_caution "Question 16 is not active."
                fi
                ;;
            17)
                OLD_AMBED="$INSTALL_AMBED"
                question_17
                if [[ "$OLD_AMBED" == "N" && "$INSTALL_AMBED" == "Y" ]]; then
                    question_18
                fi
                ;;
            18)
                if [[ "$INSTALL_AMBED" == "Y" ]]; then
                    question_18
                else
                    msg_caution "Question 18 is not active."
                fi
                ;;
            *)
                msg_caution "Invalid input. Press [ENTER] to confirm, enter a question number (1-18), or [X] to cancel."
                ;;
        esac

done

echo ""
line_type1
echo ""
center_wrap_color $BLUE_BRIGHT "$ICON_INFO UPDATING OS..."
center_wrap_color $BLUE "=================="
echo ""

apt update || error_exit "Failed to update package lists. Check your internet connection or package manager configuration."
apt full-upgrade -y || error_exit "Failed to upgrade packages. Check your internet connection or package manager configuration."

#  Apply timezone only if it's NOT the system timezone.
echo ""
print_wrapped "Timezone adjustment:"
if [[ "$TIMEZONE_USE_SYSTEM" -eq 0 ]]; then
    print_yellow "Applying new timezone: $TIMEZONE"
    timedatectl set-timezone "$TIMEZONE" || error_exit "Failed to apply timezone: $TIMEZONE"
else
    print_gray "Detected system timezone preserved: $TIMEZONE"
fi
echo ""
msg_success "System updated successfully!"
echo ""
line_type1
echo ""
center_wrap_color $BLUE_BRIGHT "$ICON_INFO INSTALLING DEPENDENCIES..."
center_wrap_color $BLUE "=============================="
echo ""

# Check available disk space (require at least 1GB)
mkdir -p "$SRCDIR" || error_exit "Failed to create $SRCDIR"
AVAIL_SPACE=$(df "$SRCDIR" | tail -1 | awk '{print $4}')
if [ "$AVAIL_SPACE" -lt 1048576 ]; then
    error_exit "Insufficient disk space. At least 1GB required in $SRCDIR"
fi

apt install -y "${DEPAPP[@]}" || error_exit "Failed to install dependencies. Check package manager configuration."

if [ "$INSTALL_AMBED" == "Y" ]; then
    apt install -y cmake || error_exit "Failed to install cmake. Check package manager configuration."
fi

PHPVER=$(php -v | head -n1 | awk '{print $2}' | cut -d. -f1,2)
if [ -z "$PHPVER" ]; then
    error_exit "PHP installation failed or version could not be determined"
fi
echo ""
print_gray "PHP version: $PHPVER"
echo ""
msg_success "Dependencies installed!"
echo ""
line_type1
echo ""
center_wrap_color $BLUE_BRIGHT "$ICON_INFO DOWNLOADING THE XLX APP..."
center_wrap_color $BLUE "=============================="
echo ""
echo ""
cd "$SRCDIR" || error_exit "Failed to change to $SRCDIR directory"
echo "Cloning repository..."
clone_ref "$XLXREP" "$XLXREP_REF" "$SRCDIR/xlxd"
if [ "$INSTALL_AMBED" == "Y" ]; then
    clone_ref "$XLXAMB" "$XLXAMB_REF" "$SRCDIR/SoftAMBE"
    echo "Applying the software transcoder patches..."
    apply_patch "$SRCDIR/SoftAMBE" softambe-gain.patch
    apply_patch "$SRCDIR/xlxd" xlx_reflector-softambe.patch
fi

cd "$SRCDIR/xlxd/src" || error_exit "Failed to change to xlxd/src directory"
make clean || error_exit "Failed to run 'make clean'. Check the Makefile and build environment."
echo "Seeding customizations..."
MAINCONFIG="$SRCDIR/xlxd/src/main.h"
if [ ! -f "$MAINCONFIG" ]; then
    error_exit "Configuration file $MAINCONFIG not found"
fi

# Since xlxd 2.7 the number of modules is the only setting still fixed at build
# time. Everything else goes to xlxd.ini, after "make install" has created it.
sed -i -E "s|^(#define[[:space:]]+NB_OF_MODULES[[:space:]]+)[0-9]+|\1$MODQTD|" "$MAINCONFIG" \
    || error_exit "Failed to set the number of modules in $MAINCONFIG"
grep -qE "^#define[[:space:]]+NB_OF_MODULES[[:space:]]+$MODQTD([[:space:]]|\$)" "$MAINCONFIG" \
    || error_exit "NB_OF_MODULES not found in $MAINCONFIG"
echo ""
echo "Reflector $XRFNUM"
echo "Ethernet IP address: $HOMEIP"
echo "Public IP address: $PUBLIP"
echo "Network adapter name: $NETACT"
echo ""
msg_success "Repository cloned and customizations applied!"
echo ""
line_type1
echo ""
center_wrap_color $BLUE_BRIGHT "$ICON_INFO COMPILING XLX REFLECTOR..."
center_wrap_color $BLUE "=============================="
echo ""
echo ""
make -j"$(nproc 2>/dev/null || echo 1)" || error_exit "Compilation failed. Check build dependencies and logs."
make install || error_exit "Installation of compiled binaries failed"
chmod 600 "$XLXINI" || error_exit "Failed to protect $XLXINI"

if [ -e "$XLXDIR/xlxd" ]; then
    echo ""
    msg_success "COMPILATION SUCCESSFUL!!!"
    echo ""
else
    echo ""
    msg_error "Compilation FAILED. Check the output for errors."
    echo ""
    exit 1
fi
line_type1
echo ""
center_wrap_color $BLUE_BRIGHT "$ICON_INFO COPYING COMPONENTS..."
center_wrap_color $BLUE "========================="
echo ""
echo ""
mkdir -p "$WEBDIR" || error_exit "Failed to create $WEBDIR directory"
echo "Downloading DMR ID file..."
DMR_OK=0

# Check file size — 10s timeout for the spider request; || true avoids pipefail
# if Content-Length header is absent or the request times out
FILE_SIZE=$(timeout 10 wget --spider --server-response "$DMRURL" 2>&1 \
    | grep -i Content-Length | awk '{print $2}' || true)

# Download with a 60s hard timeout. Using if-then suppresses set -e on pipeline
# failure, so a timeout or unreachable server does not abort the installation.
if [ -z "$FILE_SIZE" ]; then
    echo "Downloading..."
    if timeout 60 wget -q -O - "$DMRURL" | pv --force -p -t -r -b > "$XLXDIR/dmrid.dat"; then
        DMR_OK=1
    fi
else
    echo "File size: $FILE_SIZE bytes"
    if timeout 60 wget -q -O - "$DMRURL" | pv --force -p -t -r -b -s "$FILE_SIZE" > "$XLXDIR/dmrid.dat"; then
        DMR_OK=1
    fi
fi

if [ "$DMR_OK" -eq 1 ] && [ -s "$XLXDIR/dmrid.dat" ]; then
    echo "[$(date '+%F %T')] DMR ID download: SUCCESS ($(wc -c < "$XLXDIR/dmrid.dat") bytes)"
    print_green "✔ DMR ID file downloaded successfully."
else
    # Remove any partial file left by an interrupted download
    rm -f "$XLXDIR/dmrid.dat"
    echo "[$(date '+%F %T')] DMR ID download: FAILED — Server unreachable or 60s timeout exceeded — Installation continues"
    msg_warn "Warning! DMR ID file could not be downloaded (server unreachable or timed out)."
    print_orange "The reflector will work normally. DMR ID lookups will become available after the next automatic daily update runs."
fi
echo "Creating custom XLX log..."
install -m 644 "$XLXINS/systemd/xlx_log.service" /etc/systemd/system/ || error_exit "Failed to copy xlx_log.service"
install -m 755 "$XLXINS/scripts/xlx_log.sh" "$XLXDIR/" || error_exit "Failed to copy xlx_log.sh"
install -m 644 "$XLXINS/config/xlx_logrotate.conf" /etc/logrotate.d/ || error_exit "Failed to copy xlx_logrotate.conf"
echo "Seeding customizations..."
TERMXLX="$XLXDIR/xlxd.terminal"

# Safely escape variables for sed
PUBLIP_ESC=$(escape_sed "$PUBLIP")

# Create module list
if [ "$MODQTD" -lt 1 ] || [ "$MODQTD" -gt 26 ]; then
    error_exit "MODQTD out of valid range (1-26): $MODQTD"
fi
# Convert first characters (ABCDE...)
MODLIST=$(echo {A..Z} | tr -d ' ' | head -c "$MODQTD")
MODLIST_ESC=$(escape_sed "$MODLIST")

# The sample lines carry example values, so the whole line is replaced. Without a
# known public address it stays commented out.
if [ "$PUBLIP" != "0.0.0.0" ]; then
    sed -i "s|^#address.*|address $PUBLIP_ESC|" "$TERMXLX" || error_exit "Failed to apply address to $TERMXLX"
fi
sed -i "s|^#modules.*|modules $MODLIST_ESC|" "$TERMXLX" || error_exit "Failed to apply modules to $TERMXLX"
install -m 644 "$XLXINS/systemd/xlxd.service" /etc/systemd/system/ || error_exit "Failed to copy xlxd.service"

echo "Configuring $XLXINI..."
[ -f "$XLXINI" ] || error_exit "$XLXINI not found"
# Echo Test answers on 127.0.0.1:10002, the port xlxd uses for its peers. If xlxd
# also took 0.0.0.0:10002 one of them would fail to start.
LISTENIP="0.0.0.0"
if [ "$INSTALL_ECHO" == "Y" ]; then
    LISTENIP="$HOMEIP"
    [[ "$LISTENIP" != 127.* ]] || error_exit "No IPv4 network address found. Echo Test needs one for xlxd to listen on."
fi
set_ini "$XLXINI" Reflector CALLSIGN "$XRFNUM"
set_ini "$XLXINI" Reflector LISTEN_IP "$LISTENIP"
set_ini "$XLXINI" Reflector TRANSCODER_HOST "127.0.0.1"
set_ini "$XLXINI" Ports YSF_PORT "$YSFPORT"
set_ini "$XLXINI" YSF AUTOLINK_ENABLE "$AUTOLINK"
set_ini "$XLXINI" YSF DEFAULT_NODE_TX_FREQ "$YSFFREQ"
set_ini "$XLXINI" YSF DEFAULT_NODE_RX_FREQ "$YSFFREQ"
if [ "$AUTOLINK" -eq 1 ]; then
    set_ini "$XLXINI" YSF AUTOLINK_MODULE "$MODAUTO"
fi
# The shipped default is module B, which a single-module reflector does not have
if [ "$MODQTD" -lt 2 ]; then
    set_ini "$XLXINI" YSF AUTOLINK_MODULE A
    set_ini "$XLXINI" IMRS AUTOLINK_MODULE A
fi

# Link the Echo Test server to module E
if [ "$INSTALL_ECHO" == "Y" ] && ! grep -qE '^ECHO[[:space:]]' "$XLXDIR/xlxd.interlink"; then
    printf '\n# Local Echo Test server\nECHO 127.0.0.1 E\n' >> "$XLXDIR/xlxd.interlink" \
        || error_exit "Failed to add Echo Test to $XLXDIR/xlxd.interlink"
fi

echo ""
msg_success "Components copied and configured!"
echo ""

# Echo Test installation conditional
if [ "$INSTALL_ECHO" == "Y" ]; then
    line_type1
    echo ""
    center_wrap_color $BLUE_BRIGHT "$ICON_INFO INSTALLING ECHO TEST SERVER..."
    center_wrap_color $BLUE "=================================="
    echo ""
    echo ""
    cd "$SRCDIR" || error_exit "Failed to change to $SRCDIR directory"
    echo "Cloning repository..."
    clone_ref "$XLXECO" "$XLXECO_REF" "$SRCDIR/XLXEcho"
    cd XLXEcho/ || error_exit "Failed to change to XLXEcho directory"
    echo "Compiling Echo Test..."
    gcc -o xlxecho xlxecho.c || error_exit "Failed to compile Echo Test"
    echo "Copying files and adjusting properties..."
    install -m 755 xlxecho "$XLXDIR/" || error_exit "Failed to copy Echo Test binary"
    install -m 644 "$XLXINS/systemd/xlxecho.service" /etc/systemd/system/ || error_exit "Failed to copy xlxecho.service"
    echo ""
    msg_success "Echo Test server successfully installed!"
    echo ""
fi
# Software transcoder installation conditional
if [ "$INSTALL_AMBED" == "Y" ]; then
    line_type1
    echo ""
    center_wrap_color $BLUE_BRIGHT "$ICON_INFO INSTALLING SOFTWARE TRANSCODER..."
    center_wrap_color $BLUE "====================================="
    echo ""
    echo ""
    JOBS=$(nproc 2>/dev/null || echo 1)
    echo "Compiling SoftAMBE..."
    cmake -S "$SRCDIR/SoftAMBE" -B "$SRCDIR/SoftAMBE/build" -DCMAKE_BUILD_TYPE=Release \
        -DXOMBE_BUILD_TOOLS=OFF -DXOMBE_BUILD_TESTS=OFF || error_exit "Failed to configure SoftAMBE"
    cmake --build "$SRCDIR/SoftAMBE/build" -- -j"$JOBS" || error_exit "Failed to compile SoftAMBE"
    echo "Compiling ambed..."
    cd "$SRCDIR/xlxd/ambed" || error_exit "Failed to change to xlxd/ambed directory"
    make -j"$JOBS" NO_FTDI=1 SOFTAMBE_DIR="$SRCDIR/SoftAMBE" || error_exit "Failed to compile ambed"
    install -d -m 755 "$AMBEDDIR" || error_exit "Failed to create $AMBEDDIR"
    install -m 755 ambed "$AMBEDDIR/" || error_exit "Failed to install ambed"
    install -m 644 ambed.ini "$AMBEDDIR/" || error_exit "Failed to install ambed.ini"
    set_ini "$AMBEDDIR/ambed.ini" Vocoder SOFT_STREAMS "$AMBED_STREAMS"
    install -m 644 "$XLXINS/systemd/ambed.service" /etc/systemd/system/ || error_exit "Failed to copy ambed.service"
    echo ""
    msg_success "Software transcoder successfully installed! ($AMBED_STREAMS stream(s))"
    echo ""
fi
line_type1
echo ""
center_wrap_color $BLUE_BRIGHT "$ICON_INFO INSTALLING DASHBOARD..."
center_wrap_color $BLUE "==========================="
echo ""
echo ""
cd "$SRCDIR" || error_exit "Failed to change to $SRCDIR directory"
echo "Cloning repository..."
clone_ref "$XLXDSH" "$XLXDSH_REF" "$SRCDIR/XLX_Dark_Dashboard"
cp -R "$SRCDIR/XLX_Dark_Dashboard/"* "$WEBDIR/" || error_exit "Failed to copy dashboard files"


# The user database and its tools do not belong in the web folder
rm -rf "${WEBDIR:?}/users_db"
install -d -m 755 "$XLXDIR/users_db" || error_exit "Failed to create $XLXDIR/users_db"
USERSRC="$SRCDIR/XLX_Dark_Dashboard/users_db"
for f in update_db.sh reflector_user_manager.sh reflector_user_manager_pt-BR.sh case_normalizer.py create_user_db.php users_base.csv; do
    install -m 644 "$USERSRC/$f" "$XLXDIR/users_db/" || error_exit "Failed to install $XLXDIR/users_db/$f"
done

# State the dashboard keeps for the public reflector list. Only root can create
# files in /xlxd, so both are created here and handed to the web server.
printf '<?php\n\n$Hash = "%s";\n\n?>' "$(head -c 512 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | cut -c1-16)" \
    > "$XLXDIR/callinghome.php" || error_exit "Failed to create $XLXDIR/callinghome.php"
: > "$XLXDIR/lastcallhome.php" || error_exit "Failed to create $XLXDIR/lastcallhome.php"
echo "Seeding customizations..."
XLXCONFIG="$WEBDIR/pgs/config.inc.php"
if [ ! -f "$XLXCONFIG" ]; then
    error_exit "Configuration file $XLXCONFIG not found"
fi

# Escape variables for sed
EMAIL_ESC=$(escape_sed "$EMAIL")
CALLSIGN_ESC=$(escape_sed "$CALLSIGN")
HEADER_ESC=$(escape_sed "$HEADER")
FOOTER_ESC=$(escape_sed "$FOOTER")
XLXDOMAIN_ESC=$(escape_sed "$XLXDOMAIN")
COUNTRY_ESC=$(escape_sed "$COUNTRY")
COMMENT_ESC=$(escape_sed "$COMMENT")
NETACT_ESC=$(escape_sed "$NETACT")

# Apply all customizations with escaped variables
sed -i \
    -e "s|your_email|$EMAIL_ESC|g" \
    -e "s|LX1IQ|$CALLSIGN_ESC|g" \
    -e "s|MODQTD|$MODQTD|g" \
    -e "s|custom_header|$HEADER_ESC|g" \
    -e "s|custom_footnote|$FOOTER_ESC|g" \
    -e "s|your_country|$COUNTRY_ESC|g" \
    -e "s|your_comment|$COMMENT_ESC|g" \
    -e "s|netact|$NETACT_ESC|g" \
    "$XLXCONFIG" || error_exit "Failed to apply customizations to $XLXCONFIG"

# Handle URL separately due to # character
sed -i "s#http://your_dashboard#http://$XLXDOMAIN_ESC#g" "$XLXCONFIG" \
    || error_exit "Failed to apply dashboard URL to $XLXCONFIG"

cp "$XLXINS/config/apache.tbd.conf" /etc/apache2/sites-available/"$XLXDOMAIN".conf || error_exit "Failed to copy Apache config"
sed -i \
    -e "s|apache.tbd|$XLXDOMAIN_ESC|g" \
    -e "s#ysf-xlxd#html/xlxd#g" \
    /etc/apache2/sites-available/"$XLXDOMAIN".conf \
    || error_exit "Failed to apply customizations to Apache config for $XLXDOMAIN"

# Set PHP timezone - escape timezone value
TIMEZONE_ESC=$(escape_sed "$TIMEZONE")
sed -i "s|^;\\?date\\.timezone\\s*=.*|date.timezone = \"$TIMEZONE_ESC\"|" /etc/php/"$PHPVER"/apache2/php.ini \
    || error_exit "Failed to set timezone in /etc/php/$PHPVER/apache2/php.ini"

# Detect Apache user or use www-data
APACHE_USER=$(ps aux | grep -E '[a]pache|[h]ttpd' | grep -v root | head -1 | awk '{print $1}' || true)
if [ -z "$APACHE_USER" ]; then
    APACHE_USER="www-data"
fi
echo "Updating permissions..."
WEBUSER="$APACHE_USER" bash "$XLXINS/scripts/reset_permissions.sh" || error_exit "Failed to set permissions"

# Creates daily update of users.db using systemd timer
echo "Creating user_db update service..."
install -m 644 "$XLXINS"/systemd/update_XLX_db.{service,timer} /etc/systemd/system/ \
    || error_exit "Failed to copy the update_XLX_db units"
# daemon-reload and timer activation run later, after all unit files are in place (see systemctl daemon-reload below)

# Creating user database
/bin/bash "$XLXDIR/users_db/update_db.sh" || msg_warn "Warning: Failed to update user database"

# Disable the default website and add Reflector's website
/usr/sbin/a2ensite "$XLXDOMAIN".conf 2>/dev/null | head -n1 || true
/usr/sbin/a2dissite 000-default 2>/dev/null | head -n1 || true

# daemon-reload must run before starting all services
systemctl daemon-reload || error_exit "Failed to reload systemd daemon"

#  Start apache service
systemctl stop apache2 >/dev/null 2>&1 || true
systemctl start apache2 >/dev/null 2>&1 || error_exit "Failed to start Apache"
echo ""
msg_success "Dashboard successfully installed!"
echo ""

# SSL install
if [ "$INSTALL_SSL" == "Y" ]; then
    line_type1
    echo ""
    center_wrap_color $BLUE_BRIGHT "$ICON_INFO CONFIGURING SSL CERTIFICATE..."
    center_wrap_color $BLUE "=================================="
    echo ""
    echo ""
    if certbot --apache -d "$XLXDOMAIN" -n --agree-tos -m "$EMAIL"; then
        SSL_OK=1
        msg_success "SSL certificate installed successfully!"
    else
        msg_warn "Warning: SSL certificate installation failed. Dashboard will use HTTP."
    fi
fi
echo ""
msg_success "Configuration completed!"
echo ""
line_type1
echo ""
center_wrap_color $BLUE_BRIGHT "$ICON_INFO STARTING $XRFNUM REFLECTOR..."
center_wrap_color $BLUE "================================"
echo ""
echo ""

#  Starting xlx_log service
systemctl enable --now xlx_log.service >> "$LOGFILE" 2>&1 &
pid=$!
for ((i=5; i>0; i--)); do
    printf "\r${YELLOW}Initializing XLX log %2d seconds${NC}" "$i"
    sleep 1
done
wait $pid || error_exit "Failed to enable/start xlx_log.service. Check with: systemctl status xlx_log.service"

#  Starting users_db timer
echo ""
systemctl enable --now update_XLX_db.timer >> "$LOGFILE" 2>&1 &
pid=$!
for ((i=5; i>0; i--)); do
    printf "\r${YELLOW}Initializing users_db %2d seconds${NC}" "$i"
    sleep 1
done
wait $pid || error_exit "Failed to enable/start update_XLX_db.timer. Check with: systemctl status update_XLX_db.timer"

#  Starting ambed.service (if the software transcoder is installed)
echo ""
if [ "$INSTALL_AMBED" == "Y" ]; then
    systemctl enable --now ambed.service >> "$LOGFILE" 2>&1 &
    pid=$!
    for ((i=5; i>0; i--)); do
        printf "\r${YELLOW}Initializing transcoder %2d seconds${NC}" "$i"
        sleep 1
    done
    wait $pid || error_exit "Failed to enable/start ambed.service. Check with: systemctl status ambed.service"
    # Verify if service started
    if ! systemctl is-active --quiet ambed.service; then
        msg_warn "Warning: ambed service may not have started correctly."
    fi
fi

# Enable and start xlxecho.service (if Echo Test is installed)
echo ""
if [ "$INSTALL_ECHO" == "Y" ]; then
    systemctl enable --now xlxecho.service >> "$LOGFILE" 2>&1 &
    pid=$!
    for ((i=5; i>0; i--)); do
        printf "\r${YELLOW}Initializing Echo Test %2d seconds${NC}" "$i"
        sleep 1
    done
    wait $pid || error_exit "Failed to enable/start xlxecho.service. Check with: systemctl status xlxecho.service"
    # Verify echo service started
    if ! systemctl is-active --quiet xlxecho.service; then
        msg_warn "Warning: xlxecho service may not have started correctly"
    fi
fi

#  Starting xlxd.service
echo ""
systemctl enable --now xlxd.service >> "$LOGFILE" 2>&1 &
pid=$!
for ((i=10; i>0; i--)); do
    printf "\r${YELLOW}Initializing $XRFNUM %2d seconds${NC}" "$i"
    sleep 1
done
wait $pid || error_exit "Failed to enable/start xlxd.service. Check with: systemctl status xlxd.service"
# Verify service started successfully
if ! systemctl is-active --quiet xlxd.service; then
    msg_warn "Warning: xlxd service may not have started correctly. Check with: systemctl status xlxd"
fi

echo ""
echo ""
msg_success "Initialization completed!"
echo ""

# Post-installation validation
msg_note "Running post-installation validation..."
echo ""
VALIDATION_FAILED=0

# Check if xlxd binary exists
if [ ! -f "$XLXDIR/xlxd" ]; then
    msg_error "XLXD binary not found at $XLXDIR/xlxd"
    VALIDATION_FAILED=1
else
    msg_success "XLXD binary found"
fi

# Check if xlxd service is running
if systemctl is-active --quiet xlxd.service; then
    msg_success "XLXD service is running"
else
    msg_error "XLXD service is not running"
    VALIDATION_FAILED=1
fi

# Check if xlx_log service is running
if systemctl is-active --quiet xlx_log.service; then
    msg_success "XLX log service is running"
else
    msg_error "XLX log service is not running"
    VALIDATION_FAILED=1
fi

# Check if update_db.sh file exist
if [ -f "$XLXDIR/users_db/update_db.sh" ]; then
    msg_success "update_db.sh file found"
else
    msg_error "update_db.sh files not found at expected location"
fi

# Check if update_XLX_db.service file exist
if [ -f "/etc/systemd/system/update_XLX_db.service" ]; then
    msg_success "update_XLX_db.service file found"
else
    msg_error "update_XLX_db.service files not found at expected location"
fi

# Check if update_XLX_db.timer is running
if systemctl is-active --quiet update_XLX_db.timer; then
    msg_success "Update users_db timer is running"
else
    msg_error "Update users_db timer is not running"
    VALIDATION_FAILED=1
fi

# Check if Apache is running
if systemctl is-active --quiet apache2; then
    msg_success "Apache service is running"
else
    msg_error "Apache service is not running"
fi

# Check if dashboard files exist
if [ -f "$WEBDIR/index.php" ]; then
    msg_success "Dashboard files found"
else
    msg_error "Dashboard files not found at expected location"
fi

# Check if echo service is running (if installed)
if [ "$INSTALL_ECHO" == "Y" ]; then
    if systemctl is-active --quiet xlxecho.service; then
        msg_success "Echo Test service is running"
    else
        msg_error "Echo Test service is not running"
    fi
fi

# Check if ambed service is running (if installed)
if [ "$INSTALL_AMBED" == "Y" ]; then
    if systemctl is-active --quiet ambed.service; then
        msg_success "Software transcoder (ambed) is running"
    else
        msg_error "Software transcoder (ambed) is not running"
    fi
fi

if [ "$VALIDATION_FAILED" -eq 1 ]; then
    echo ""
    msg_caution "Some validation checks failed. Please review the installation logs."
    msg_note "You can check service status with: systemctl status xlxd.service"
fi

echo ""
line_type2
echo ""
echo ""
center_wrap_color $BLUE_BRIGHT "$ICON_OK REFLECTOR INSTALLED SUCCESSFULLY!!!"
echo ""
echo ""
line_type2
echo ""
center_wrap_color $GREEN "Your Reflector $XRFNUM is now installed and running!"
echo ""
center_wrap_color $GREEN "For Public Reflectors:"
echo ""
center_wrap_color $GREEN "• If your XLX number is available it's expected to be listed on the public list shortly, typically within an hour. If you don't want the reflector to be published just set callinghome to [false] in the main configuration file: $XLXCONFIG."
center_wrap_color $GREEN "• Many other settings can be changed in this file."
center_wrap_color $GREEN "• The reflector itself is configured in $XLXINI. Each setting there says if it needs a restart."
if [ "$INSTALL_AMBED" == "Y" ]; then
    center_wrap_color $GREEN "• Transcoder audio levels are in $AMBEDDIR/ambed.ini."
fi
center_wrap_color $GREEN "• More Information about XLX Reflectors: $INFREF"
if [[ "$SSL_OK" -eq 1 ]]; then
    SSLTYPE="https"
else
    SSLTYPE="http"
fi
center_wrap_color $GREEN "• Your $XRFNUM dashboard should now be accessible at $SSLTYPE://$XLXDOMAIN"
echo ""
line_type2
