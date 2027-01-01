#!/usr/bin/env bash
# birdid-setup.sh - set up Soluti's Bird ID and Firefox ESR in a Distrobox.
#
#   ./birdid-setup.sh
#
# Safe to run again. Run as your normal user, not root.
# It assumes SELinux is disabled or permissive, and warns if it is enforcing.
#
# HOW TO READ THIS SCRIPT
# Functions are defined first and run from "main" at the bottom. They follow
# the sections of birdid-distrobox-tutorial.md:
#
#   Tutorial section                         Function here
#   1. Create the box and install Bird ID    setup_box, write_box_script
#   2. Install Firefox in the box            end of write_box_script
#   3. Register                              left to you (printed at the end)
#   4. Load Bird ID in Firefox               left to you (printed at the end)
#
# Bird ID's library, vault-pkcs11.so, acts as a virtual token. It lives in the
# box, and the box's Firefox loads it directly.
#
# Stop on any error, unset variable or failed pipeline.
set -euo pipefail

# --- Names and paths ---------------------------------------------------------
BOX=birdid
# Keep 22.04. From 24.04 on, Firefox gets p11-kit's module instead of Bird ID's
# when it loads vault-pkcs11.so (see the tutorial).
VERSION=22.04
STATE="$HOME/.local/share/birdid-setup"  # this script's own files

# --- Small helpers -----------------------------------------------------------
say()     { printf '\n==> %s\n' "$*"; }
die()     { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
need()    { command -v "$1" >/dev/null || die "'$1' is not installed on the host."; }
confirm() { local a; read -rp "$1 [y/N] " a || return 1; [[ $a == [yY]* ]]; }
# Run a command inside the box, without a terminal.
# Keep arguments free of quotes and $: older distrobox versions mangle them.
in_box()  { distrobox enter --no-tty --name "$BOX" -- "$@" </dev/null; }

# This setup was not tested with SELinux enforcing, so warn about it. The file
# holds 1 when enforcing and 0 when permissive; it is missing when disabled.
warn_selinux() {
  [[ $(cat /sys/fs/selinux/enforce 2>/dev/null) == 1 ]] || return 0
  printf '\nWARNING: SELinux is enforcing. This setup assumes it is disabled or permissive, and\n'
  printf 'was not tested with it: SELinux may block the box or the programs in it.\n'
}

# --- Tutorial: 1. Install Bird ID, and 2. Install Firefox --------------------
# Your home folder is shared with the box, so the script is saved there and
# then run inside the box by setup_box. Everything up to the closing EOF is
# the content of that file.
# box.sh runs inside the box. $1 = file that receives the library path.
write_box_script() {
  cat > "$STATE/box.sh" <<'EOF'
#!/bin/bash
set -euo pipefail
APT="sudo DEBIAN_FRONTEND=noninteractive apt-get"
find_lib() { find /opt -name vault-pkcs11.so 2>/dev/null | sed -n 1p || true; }

# Install Bird ID, unless a previous run already did.
if [ -z "$(find_lib)" ]; then
  $APT update
  $APT install -y wget gnupg libnss3 libgbm1 libasound2
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT; chmod 755 "$tmp"
  wget -O "$tmp/birdid.deb" https://s3-sa-east-1.amazonaws.com/repo.birdid.com.br/tokenvirtual/stable/linux/x64/birdID-Desktop.deb
  $APT install -y "$tmp/birdid.deb"
fi
# Tell the host side where the library is.
lib=$(find_lib)
[ -n "$lib" ] || { echo "vault-pkcs11.so not found under /opt" >&2; exit 1; }
printf '%s\n' "$lib" > "$1"

# Add the Bird ID assistant to the host's application menu.
desktop=$(grep -rli birdid /usr/share/applications | sed -n 1p || true)
if [ -n "$desktop" ]; then distrobox-export --app "$desktop"
else echo "WARNING: no Bird ID menu entry found to export" >&2; fi

# --- Tutorial: 2. Install Firefox in the box ---
# Uses Mozilla's repository because Ubuntu's firefox package only installs a
# Snap, which generally does not work in a box.
if ! command -v firefox-esr >/dev/null; then
  # Download Mozilla's signing key and check it before trusting it.
  key=$(mktemp)
  wget -qO "$key" https://packages.mozilla.org/apt/repo-signing-key.gpg
  gpg --show-keys --with-colons "$key" 2>/dev/null \
    | grep -q '^fpr:*35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3:' \
    || { echo "Mozilla signing key does not match the published fingerprint" >&2; exit 1; }
  sudo install -D -m 644 "$key" /etc/apt/keyrings/packages.mozilla.org.asc; rm -f "$key"
  # Add the repository, then install Firefox ESR.
  printf '%s\n' 'Types: deb' 'URIs: https://packages.mozilla.org/apt' 'Suites: mozilla' \
    'Components: main' 'Signed-By: /etc/apt/keyrings/packages.mozilla.org.asc' \
    | sudo tee /etc/apt/sources.list.d/mozilla.sources >/dev/null
  $APT update
  $APT install -y firefox-esr
fi
# Run it through X11. Ubuntu 22.04's Wayland library does not know the scroll
# events that newer desktops send, and Firefox crashes on the first one.
printf '%s\n' '#!/bin/sh' 'GDK_BACKEND=x11 exec /usr/bin/firefox-esr "$@"' \
  | sudo tee /usr/local/bin/firefox-esr >/dev/null
sudo chmod 755 /usr/local/bin/firefox-esr
# Never offer to become the default browser: the home folder is shared, so that
# would change the host's.
sudo mkdir -p /etc/firefox/policies
echo '{"policies":{"DontCheckDefaultBrowser":true,"UserMessaging":{"SkipOnboarding":true}}}' \
  | sudo tee /etc/firefox/policies/policies.json >/dev/null
# Add it to the host's application menu, with its own profile. The box shares
# your home folder, so it would otherwise use the host Firefox's profile.
profile="$HOME/.local/share/birdid-setup/firefox-profile"
mkdir -p "$profile"
distrobox-export --app firefox-esr --extra-flags "--profile $profile"
EOF
}

# --- Tutorial: 1. Create the box ---------------------------------------------
setup_box() {
  local have
  # Reuse the box if it exists and fits; never delete it automatically.
  if distrobox list --no-color | awk -F'|' '{gsub(/ /,"",$2); print $2}' | grep -qx "$BOX"; then
    have=$(in_box cat /etc/os-release | sed -n 's/^VERSION_ID="\(.*\)"/\1/p')
    [[ $have == "$VERSION" ]] || die "Box '$BOX' is version ${have:-unknown}, but Bird ID needs Ubuntu $VERSION.
Recreate it (this deletes the box), then run this script again:
  distrobox rm $BOX"
    say "Using the existing box '$BOX'"
  else
    say "Creating box '$BOX' from ubuntu:$VERSION"
    distrobox create --yes --name "$BOX" --image "docker.io/library/ubuntu:$VERSION"
  fi
  say "Installing inside the box (the first run can take several minutes)"
  write_box_script
  # box.sh writes the library path to lib-path; read it back into LIB.
  rm -f "$STATE/lib-path"
  in_box bash "$STATE/box.sh" "$STATE/lib-path" \
    || die "Installation inside the box failed; see the messages above. You can run this script again."
  LIB=$(<"$STATE/lib-path")
}

# --- main --------------------------------------------------------------------
[[ $# -eq 0 ]] || { sed -n '2,7s/^# \{0,1\}//p' "$0"; exit 2; }
[[ $EUID -ne 0 ]] || die "Run this as your normal user, not root."

# Check the requirements before changing anything.
[[ $(uname -m) == x86_64 ]] || die "Soluti's Linux package is x86_64 only."
need distrobox
warn_selinux

# Show the plan and ask. Nothing has been changed up to here.
cat <<EOF

This will:
  - create or reuse the box '$BOX' (ubuntu:$VERSION)
  - download and install Bird ID from Soluti (over HTTPS; no checksum check)
  - install Firefox ESR from Mozilla's repository in the box

EOF
confirm "Continue?" || { echo "Nothing was changed."; exit 1; }

mkdir -p "$STATE"
setup_box

# Print the steps that need you: tutorial "3. Register" and
# "4. Load Bird ID in Firefox".
cat <<EOF

Done. Three steps are left for you, in this order:
  1. Open "Assistente-Desktop-BirdID (on $BOX)" from your menu and register it.
     Your certificate must already be issued in the phone app or portal.
  2. Open "Firefox (on $BOX)" from your menu and go to
     Settings > Privacy & Security > Security Devices > Load.
  3. Name it "Bird ID", type this path and click OK:

     $LIB

Update the box regularly: distrobox upgrade $BOX
EOF
