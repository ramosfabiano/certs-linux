# A3 token (GD StarSign CUT / SafeSign) on Linux with Distrobox

> [!NOTE]
> **This setup works with a real token.** A GD StarSign token with a valid A3 certificate was used to log in to gov.br from the box's Firefox and to sign a PDF with Okular.
>
> **Tested with a real token (January 2027, on Debian 13 with GNOME 48):**
>
> - The script creates the box and installs SafeSign 4.7.0 and Firefox ESR 153.
> - All the steps of `./safesign-setup.sh check` pass, from the USB port to the driver.
> - Firefox loads SafeSign by itself, asks for the PIN and logs in to gov.br.
> - Okular, in the same box, signs a PDF with the token, and the government's validator ([validar.iti.gov.br](https://validar.iti.gov.br)) accepts the signature.
>
> **Tested without a real token:**
>
> - On a disposable Fedora 45 system, the script runs and SafeSign talks to the card service through a virtual reader.
>
> **Not tested:**
>
> - Other signing programs, such as Web PKI or Assinador Serpro.
> - Logging in to sites other than gov.br.
> - Issuing or renewing a certificate, or changing the PIN.
> - A real token on Fedora or Ubuntu, or other token models.
> - SELinux in enforcing mode.

This tutorial lets you use an A3 certificate stored on a GD StarSign USB token from Firefox. The SafeSign driver and Firefox go in an Ubuntu container box; the host only needs the standard smart card service, Distrobox and Podman.

`safesign-setup.sh` does steps 1 to 3. Step 1 changes your system, so the script shows the `sudo` commands and asks before running them:

```bash
./safesign-setup.sh            # set everything up
./safesign-setup.sh check      # test with the token plugged in
./safesign-setup.sh remove     # offer to turn pcscd off, and show how to delete the box
```

## Before you start

- **This is for using a certificate you already have.** To issue or renew one, ask your certificate authority whether it supports Linux.
- **Don't guess the PIN.** A few wrong attempts lock it, and unlocking needs the PUK. If you lose both, you lose the certificate.
- **Be careful in Tokenadmin**, SafeSign's token manager. Initializing (wiping) the token erases the certificate for good.
- **Don't install OpenSC** (`opensc`, `opensc-pkcs11`) on the host or in the box. It probes StarSign tokens and can hang them.
- **SELinux is assumed to be disabled or permissive.** This matters mostly on Fedora, where it is enforcing by default. Check with `getenforce`. If it says `Enforcing`, the script warns you but goes on: this setup wasn't tested that way, and SELinux may keep the box from reaching `pcscd` or the token.

## 1. Prepare the host

`pcscd` is the service that talks to the USB token. These commands also remove OpenSC, which can hang StarSign tokens. Keep it only if you use other smart cards.

On Debian or Ubuntu:

```bash
sudo apt remove opensc opensc-pkcs11
sudo systemctl unmask pcscd.socket pcscd.service
sudo apt update
sudo apt install pcscd libccid podman distrobox
sudo systemctl enable --now pcscd.socket
```

On Fedora:

```bash
sudo dnf remove opensc opensc-libs
sudo systemctl unmask pcscd.socket pcscd.service
sudo dnf install pcsc-lite pcsc-lite-ccid podman distrobox
sudo systemctl enable --now pcscd.socket
```

`unmask` only matters if the service was masked, for example by a hardening script.

On other systems, including Fedora Silverblue, install the same programs your system's way. The script checks for them but doesn't install them there.

## 2. Create the box and install SafeSign

On the host:

```bash
distrobox create --name safesign --image docker.io/library/ubuntu:26.04 \
  --additional-flags "--label org.opencontainers.image.description=safesign"
distrobox enter safesign
```

Keep to Ubuntu 26.04. Version 24.04 can't talk to Debian 13's `pcscd`.

The `--label` replaces the image's description, which has several lines. Distrobox 1.8 mistakes the last one for another box.

Inside the box:

```bash
sudo apt update
sudo apt install -y wget gnupg unzip p11-kit
wget -O /tmp/safesign.zip https://assets.ctfassets.net/zuadwp3l2xby/2TPg20peiCD4cIwcFyWeb4/bb4acc4cd3cbfc76bfb07fdf6b0388f1/SafeSign_IC_Standard_Linux_ub2604_4.7.0.0-AET.000.zip
echo "15c374b1dd4b113feab29756d73dd19b966b1aa2cdc6cd33da56a31dc0b51c8b  /tmp/safesign.zip" | sha256sum -c
```

Go on only if it says `OK`:

```bash
unzip -p /tmp/safesign.zip '*.deb' > /tmp/safesign.deb
sudo apt install -y /tmp/safesign.deb
distrobox-export --app tokenadmin
ls -l /run/pcscd/pcscd.comm
```

`ls` should show a link to the host's socket. If it doesn't, finish step 1, then run `distrobox stop safesign` and enter the box again.

## 3. Install Firefox in the box

Still inside the box, install Firefox ESR from Mozilla's repository. Ubuntu's own package only installs a Snap.

```bash
wget -qO /tmp/mozilla.asc https://packages.mozilla.org/apt/repo-signing-key.gpg
gpg --show-keys /tmp/mozilla.asc
```

The fingerprint must be `35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3`. Then:

```bash
sudo install -D -m 644 /tmp/mozilla.asc /etc/apt/keyrings/packages.mozilla.org.asc
sudo tee /etc/apt/sources.list.d/mozilla.sources >/dev/null <<'EOF'
Types: deb
URIs: https://packages.mozilla.org/apt
Suites: mozilla
Components: main
Signed-By: /etc/apt/keyrings/packages.mozilla.org.asc
EOF
sudo apt update && sudo apt install -y firefox-esr

# Make this Firefox load SafeSign by itself, and not offer to become the default browser
sudo mkdir -p /etc/firefox/policies
echo '{"policies":{"DontCheckDefaultBrowser":true,"UserMessaging":{"SkipOnboarding":true},"SecurityDevices":{"Add":{"SafeSign":"/usr/lib/libaetpkss.so"}}}}' \
  | sudo tee /etc/firefox/policies/policies.json

# Use a separate profile, so it doesn't clash with a Firefox in another box
mkdir -p ~/.local/share/safesign-setup/firefox-profile
distrobox-export --app firefox-esr --extra-flags "--profile $HOME/.local/share/safesign-setup/firefox-profile"
exit
```

Plug the token in and open **Firefox (on safesign)** from your host menu. There is nothing to load by hand.

The box shares your home folder, so making this Firefox the default browser would change it for your whole desktop. The policy turns off Firefox's offer to do that. Don't accept it in Firefox's settings either.

This browser doesn't update with your host. Update it regularly with `distrobox upgrade safesign`.

## 4. Check the token

With the token plugged in, run `./safesign-setup.sh check`. It follows the path from the USB port to the driver and stops at the first problem.

By hand, this should list your token. The output shows your name and the token's serial number, so remove them before sharing it:

```bash
distrobox enter safesign -- p11-kit list-tokens --provider=/usr/lib/libaetpkss.so pkcs11:
```

Then try a site that asks for a certificate, such as the gov.br login. Seeing the token isn't enough: only a real login proves that signing works.

## 5. Sign a PDF (optional)

The script doesn't do this step. Firefox can't sign PDFs with a certificate, but Okular can. It is a large install, all inside the box:

```bash
distrobox enter safesign -- sudo apt install okular
```

Close the box's Firefox, plug in the token and open a PDF. Use an unimportant one the first time:

```bash
distrobox enter safesign -- okular ~/test.pdf
```

Show Okular where the token is. This is only needed once:

1. Go to **Settings → Configure Backends → PDF**. If there is a **Signature backend** option, choose **NSS**.
2. Under **Certificate Database**, choose **Custom** and enter this path, with your own username:

```text
/home/YOUR-USERNAME/.local/share/safesign-setup/firefox-profile
```

3. Click **OK**, then close and reopen Okular.

To sign, go to **Tools → Digitally Sign**, draw a rectangle for the signature, choose your certificate, type the PIN and save a new file. If it says the PIN is wrong, stop: a few wrong attempts lock the token.

The signatures panel should say the signature is valid. A warning that the certificate's issuer is unknown or untrusted is expected.

To check a signed file, upload it to the government's validator, [validar.iti.gov.br](https://validar.iti.gov.br). It accepted a file signed this way. Some organizations may still ask for a specific signature format or program, so check their rules first.

## Troubleshooting

- **No token on USB:** try another port, without a hub. `lsusb` should list vendor `1059`.
- **The box can't see `pcscd`:** the box started before the service was on. Run `distrobox stop safesign` and try again.
- **`Access denied` in `journalctl -u pcscd`:** Debian only allows smart cards for a user with an active desktop session. Run it from your desktop, not over SSH.
- **`Communication protocol mismatch` in `journalctl -u pcscd`:** on Fedora this is only a warning. The box's library is a little older than the host's service, and they still work together.
- **Fedora: the box can't reach `pcscd`, or the token doesn't show up:** if `getenforce` says `Enforcing`, look for denials with `sudo ausearch -m avc -ts recent`.
- **SafeSign doesn't see the token:** unplug it, plug it in again, and make sure OpenSC isn't installed.
- **`distrobox upgrade --all` asks to create a box with a long, strange name:** answer `n`. The box was created without the `--label` in step 2. Recreate it, or upgrade it by name: `distrobox upgrade safesign`.
- **The token is missing in Firefox:** plug it in, then fully restart Firefox.

## Remove

This deletes the box and its Firefox profile, including bookmarks and saved passwords. On the host:

```bash
distrobox rm safesign
rm -r ~/.local/share/safesign-setup
```

If nothing else uses smart cards, turn the service off on the host. Its packages stay installed. `./safesign-setup.sh remove` offers to do this for you:

```bash
sudo systemctl disable --now pcscd.socket pcscd.service
sudo systemctl mask pcscd.socket pcscd.service
```

## Scope

This covers logging in with the box's Firefox and signing PDFs with Okular. Signing programs that some sites ask for, such as Web PKI, need their own setup, which is easiest in the same box. When one asks for the driver's file, it is `/usr/lib/libaetpkss.so`.

## References

- [KPN: SafeSign downloads](https://www.kpn.com/zakelijk/pki-certificaten/installatie/usb-en-smartcard): where the SafeSign link comes from. KPN is a Dutch certificate authority. The package has no vendor signature, so the checksum above only proves you got the same file that was tested here.
- [G+D Brazil: SafeSign](https://safesign.gdamericadosul.com.br/download): the token maker's own download page. Avoid `gdburti.com.br`, which no longer belongs to the company.
- [distrobox-adv-br](https://github.com/pedrohqb/distrobox-adv-br): the inspiration for this setup. It will be archived in early 2027.
- [Tessera](https://github.com/pedrohqb/tessera): its successor, without a container. It can't sign on Debian 13, whose p11-kit is too old. Its notes are the source for the OpenSC warning.
- [Mozilla: Install Firefox on Linux](https://support.mozilla.org/en-US/kb/install-firefox-linux)
