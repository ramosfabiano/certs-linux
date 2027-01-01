#!/usr/bin/env bash
# safesign-setup.sh - use an A3 token (GD StarSign CUT, SafeSign driver) from a Distrobox.
#
#   ./safesign-setup.sh            set up SafeSign and Firefox in a box
#   ./safesign-setup.sh check      test the setup with the token plugged in
#   ./safesign-setup.sh remove     offer to turn pcscd off, and show how to delete the box
#
# Safe to run again. Run as your normal user, not root. If the host needs
# changes (Debian, Ubuntu or Fedora), it shows the sudo commands and asks first.
# It assumes SELinux is disabled or permissive, and warns if it is enforcing.
#
# HOW TO READ THIS SCRIPT
# Functions are defined first and run from "main" at the bottom. They follow
# the sections of safesign-distrobox-tutorial.md:
#
#   Tutorial section                       Function here
#   Before you start (SELinux)             warn_selinux
#   1. Prepare the host                    setup_host
#   2. Create the box, install SafeSign    setup_box, write_box_script
#   3. Install Firefox in the box          end of write_box_script
#   4. Check the token                     check
#   Remove                                 stop_pcscd
#
# The host's pcscd talks to the USB token. SafeSign's library, in the box,
# talks to pcscd through a socket that Distrobox shares with the box.
#
# Stop on any error, unset variable or failed pipeline.
set -euo pipefail

# --- Names and paths ---------------------------------------------------------
BOX=safesign
# Works with the pcscd of Debian 13, Fedora 45 and Ubuntu 24.04 and 26.04.
# Ubuntu 24.04 in the box cannot talk to Debian 13's.
IMAGE=docker.io/library/ubuntu:26.04
LIB=/usr/lib/libaetpkss.so  # SafeSign's library, inside the box
STATE="$HOME/.local/share/safesign-setup"  # this script's own files
# How to run this script again. There is no file if it was run with wget.
SELF=$0
# shellcheck disable=SC2016  # printed for the user to run, not expanded here
[[ -f $0 ]] || SELF='bash -c "$(wget -qO- https://raw.githubusercontent.com/ramosfabiano/certs-linux/main/safesign-setup.sh)" safesign-setup.sh'

# --- Small helpers -----------------------------------------------------------
say()     { printf '\n==> %s\n' "$*"; }
die()     { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
need()    { command -v "$1" >/dev/null || die "'$1' is not installed on the host."; }
confirm() { local a; read -rp "$1 [y/N] " a || return 1; [[ $a == [yY]* ]]; }
# Run a command inside the box, without a terminal.
in_box()  { distrobox enter --no-tty --name "$BOX" -- "$@" </dev/null; }

# --- Tutorial: 1. Prepare the host -------------------------------------------
# Ask systemd too, because the socket file stays behind when pcscd is turned off.
pcscd_on() {
  [[ -S /run/pcscd/pcscd.comm ]] \
    && { systemctl is-active --quiet pcscd.socket || systemctl is-active --quiet pcscd.service; }
}
installed() {
  case $PKG in
    apt) [[ $(dpkg-query -W -f '${db:Status-Status}' "$1" 2>/dev/null) == installed ]] ;;
    dnf) rpm -q "$1" >/dev/null 2>&1 ;;
  esac
}
# Show commands and run them if you agree. Returns 1 if you do not.
offer() {
  local question=$1 c; shift
  printf '  %s\n' "$@"
  echo
  confirm "$question" || return 1
  for c in "$@"; do
    say "$c"
    bash -c "$c" || die "This command failed: $c"
  done
}
# Work out what the host is missing and offer to fix it.
setup_host() {
  local ids p want opensc missing=() unwanted=() todo=()
  ids=" $(sed -n 's/^ID\(_LIKE\)\{0,1\}=//p' /etc/os-release | tr -d '"' | tr '\n' ' ')"
  case $ids in
    *' debian '*) PKG=apt; want='pcscd libccid'; opensc='opensc opensc-pkcs11' ;;
    *' fedora '*) PKG=dnf; want='pcsc-lite pcsc-lite-ccid'; opensc='opensc opensc-libs' ;;
    *) return 0 ;;  # unknown system: the checks that follow say what is needed
  esac
  # Image-based systems such as Silverblue do not install packages this way.
  [[ ! -e /run/ostree-booted ]] || return 0

  for p in $want;   do installed "$p" || missing+=("$p"); done
  for p in $opensc; do ! installed "$p" || unwanted+=("$p"); done
  command -v podman >/dev/null || command -v docker >/dev/null || missing+=(podman)
  command -v distrobox >/dev/null || missing+=(distrobox)

  if [[ ${#unwanted[@]} -gt 0 ]]; then todo+=("sudo $PKG remove ${unwanted[*]}"); fi
  if [[ $(systemctl is-enabled pcscd.socket pcscd.service 2>/dev/null) == *masked* ]]; then
    todo+=("sudo systemctl unmask pcscd.socket pcscd.service")
  fi
  if [[ ${#missing[@]} -gt 0 ]]; then
    [[ $PKG != apt ]] || todo+=("sudo apt update")
    todo+=("sudo $PKG install -y ${missing[*]}")
  fi
  if ! pcscd_on || ! systemctl is-enabled --quiet pcscd.socket; then
    todo+=("sudo systemctl enable --now pcscd.socket")
  fi
  [[ ${#todo[@]} -gt 0 ]] || return 0

  say "Your system needs some changes first"
  [[ ${#unwanted[@]} -eq 0 ]] \
    || echo "OpenSC can hang StarSign tokens, so it is removed. Say no if you use other smart cards."
  echo "These commands change your system, not just the box:"
  echo
  offer "Run them now?" "${todo[@]}" || echo "Skipped. Nothing was changed on your system."
}
# Everything was tested without SELinux, so warn if it is enforcing. The file
# holds 1 when enforcing and 0 when permissive; it is missing when disabled.
warn_selinux() {
  [[ $(cat /sys/fs/selinux/enforce 2>/dev/null) == 1 ]] || return 0
  printf '\nWARNING: SELinux is enforcing. This setup assumes it is disabled or permissive, and\n'
  printf 'was not tested with it: SELinux may keep the box from reaching pcscd or the token.\n'
}
need_pcscd() {
  pcscd_on || die "The host's smart card service (pcscd) is not running.
Install pcsc-lite and its CCID driver, then turn it on:
  sudo systemctl enable --now pcscd.socket"
}

# --- Tutorial: 2. Install SafeSign, and 3. Install Firefox -------------------
# Your home folder is shared with the box, so the script is saved there and
# then run inside the box by setup_box.
write_box_script() {
  cat > "$STATE/box.sh" <<'EOF'
#!/bin/bash
set -euo pipefail
APT="sudo DEBIAN_FRONTEND=noninteractive apt-get"

# Install SafeSign, unless the box already has this version. The link is the one
# on KPN's page: https://www.kpn.com/zakelijk/pki-certificaten/installatie/usb-en-smartcard
if [ "$(dpkg-query -W -f '${Version}' safesignidentityclient 2>/dev/null)" != 4.7.0.0-AET.000 ]; then
  $APT update
  $APT install -y wget gnupg unzip p11-kit
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT; chmod 755 "$tmp"
  wget -O "$tmp/safesign.zip" https://assets.ctfassets.net/zuadwp3l2xby/2TPg20peiCD4cIwcFyWeb4/bb4acc4cd3cbfc76bfb07fdf6b0388f1/SafeSign_IC_Standard_Linux_ub2604_4.7.0.0-AET.000.zip
  echo "15c374b1dd4b113feab29756d73dd19b966b1aa2cdc6cd33da56a31dc0b51c8b  $tmp/safesign.zip" | sha256sum -c \
    || { echo "The SafeSign download does not match the expected checksum" >&2; exit 1; }
  unzip -p "$tmp/safesign.zip" '*.deb' > "$tmp/safesign.deb"
  $APT install -y "$tmp/safesign.deb"
fi
# Add SafeSign's token manager to the host's application menu.
distrobox-export --app tokenadmin

# --- Tutorial: 3. Install Firefox in the box ---
if ! command -v firefox-esr >/dev/null; then
  # Download Mozilla's signing key and check it before trusting it.
  key=$(mktemp)
  wget -qO "$key" https://packages.mozilla.org/apt/repo-signing-key.gpg
  gpg --show-keys --with-colons "$key" 2>/dev/null \
    | grep -q '^fpr:*35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3:' \
    || { echo "Mozilla signing key does not match the published fingerprint" >&2; exit 1; }
  sudo install -D -m 644 "$key" /etc/apt/keyrings/packages.mozilla.org.asc; rm -f "$key"
  printf '%s\n' 'Types: deb' 'URIs: https://packages.mozilla.org/apt' 'Suites: mozilla' \
    'Components: main' 'Signed-By: /etc/apt/keyrings/packages.mozilla.org.asc' \
    | sudo tee /etc/apt/sources.list.d/mozilla.sources >/dev/null
  $APT update
  $APT install -y firefox-esr
fi
# Make this Firefox load SafeSign by itself, and never offer to become the
# default browser: the home folder is shared, so that would change the host's.
sudo mkdir -p /etc/firefox/policies
echo '{"policies":{"DontCheckDefaultBrowser":true,"UserMessaging":{"SkipOnboarding":true},"SecurityDevices":{"Add":{"SafeSign":"/usr/lib/libaetpkss.so"}}}}' \
  | sudo tee /etc/firefox/policies/policies.json >/dev/null
# Give it its own profile, so it does not clash with another box's Firefox.
profile="$HOME/.local/share/safesign-setup/firefox-profile"
mkdir -p "$profile"
distrobox-export --app firefox-esr --extra-flags "--profile $profile"
EOF
}

# --- Tutorial: 2. Create the box ---------------------------------------------
setup_box() {
  # Reuse the box if it exists; never delete it automatically.
  if distrobox list --no-color | awk -F'|' '{gsub(/ /,"",$2); print $2}' | grep -qx "$BOX"; then
    say "Using the existing box '$BOX'"
  else
    say "Creating box '$BOX' from $IMAGE"
    # Ubuntu 26.04's image has a description of several lines, which Distrobox
    # mistakes for another box in "list" and "upgrade --all". Make it one line.
    distrobox create --yes --name "$BOX" --image "$IMAGE" \
      --additional-flags "--label org.opencontainers.image.description=$BOX"
  fi
  say "Installing inside the box (the first run can take several minutes)"
  write_box_script
  in_box bash "$STATE/box.sh" \
    || die "Installation inside the box failed; see the messages above. You can run this script again."
  # Distrobox links the host's sockets when the box starts, so a box that was
  # already running when pcscd was turned on needs a restart.
  if ! in_box test -S /run/pcscd/pcscd.comm; then
    say "Restarting the box so it can see pcscd"
    distrobox stop --yes "$BOX"
    in_box test -S /run/pcscd/pcscd.comm || die "The box cannot see the host's pcscd."
  fi
}

# --- Tutorial: 4. Check the token --------------------------------------------
# Follows the path from the USB port to the driver and stops at the first gap.
check() {
  local tokens
  grep -qsx 1059 /sys/bus/usb/devices/*/idVendor || die "No StarSign token found on USB. Plug it in and try again."
  echo "ok  token found on USB"
  need_pcscd
  echo "ok  the host's pcscd is on"
  in_box test -S /run/pcscd/pcscd.comm || die "The box cannot see pcscd. Run: distrobox stop $BOX"
  echo "ok  the box can see it"
  tokens=$(in_box p11-kit list-tokens --provider="$LIB" pkcs11: 2>/dev/null || true)
  [[ $tokens == *token:* ]] || die "SafeSign does not see the token. Unplug it, plug it in and try again.
Then see: journalctl -u pcscd -e"
  # Do not print $tokens: it has the owner's name and the token's serial number.
  echo "ok  SafeSign sees the token"
}

# --- Tutorial: Remove --------------------------------------------------------
# Turn pcscd off and mask it. The packages stay installed.
stop_pcscd() {
  pcscd_on || return 0
  say "The host's smart card service (pcscd) is still on"
  echo "If no other program uses smart cards, you can turn it off:"
  echo
  offer "Turn it off now?" \
    "sudo systemctl disable --now pcscd.socket pcscd.service" \
    "sudo systemctl mask pcscd.socket pcscd.service" || echo "Left on."
}

# --- main --------------------------------------------------------------------
[[ $EUID -ne 0 ]] || die "Run this as your normal user, not root."

case ${1:-} in
  '') ;;
  check) check; exit ;;
  remove)
    stop_pcscd
    printf '\nTo delete the box and what is in it: distrobox rm %s\n' "$BOX"
    printf 'To delete its Firefox profile and leftovers: rm -r %s\n' "$STATE"
    exit ;;
  *) sed -n '2,10s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac

# Check the requirements before changing anything.
[[ $(uname -m) == x86_64 ]] || die "SafeSign's Linux package is x86_64 only."
warn_selinux
setup_host
need distrobox
need_pcscd

# Show the plan and ask.
cat <<EOF

This will:
  - create or reuse the box '$BOX' ($IMAGE)
  - download SafeSign 4.7 (checksum verified) and install it in the box
  - install Firefox ESR from Mozilla's repository in the box

EOF
confirm "Continue?" || { echo "Stopped. The box was not touched."; exit 1; }

mkdir -p "$STATE"
setup_box

# Print the steps that need you.
cat <<EOF

Done. Next:
  1. Plug the token in and run: $SELF check
  2. Open "Firefox (on $BOX)" from your host menu. SafeSign is already loaded.

Update the box regularly: distrobox upgrade $BOX
EOF
