# Bird ID (Soluti) on Linux with Distrobox

> [!WARNING]
> **This setup has not been proven to work from start to finish.** It was tested without a Bird ID account, so nobody has logged in to a site or signed anything with it yet. 
>
> **Tested (January 2027, on Debian 13 with GNOME 48):**
>
> - The script creates the box and installs Bird ID 2.4.5 and Firefox ESR 153.
> - The box's Firefox opens on the desktop. 
> - Firefox finds Bird ID's library but refuses to load it: likely because there is no registered account yet (see [step 3](#3-register)).
>
> **Not tested:**
>
> - Opening the Bird ID assistant and registering an account.
> - Firefox loading the library once an account is registered. This is expected to work, but hasn't been seen.
> - Logging in to any site, including gov.br.
> - Signing documents.

This tutorial installs Soluti's Bird ID desktop assistant and Firefox in an Ubuntu container box so you can use your certificate. This mechanism allows ***using*** a certificate you already have, not  ***issuing*** one.

`birdid-setup.sh` does steps 1 and 2 for you.

## Before you start: issuing or using?

| What you want to do | Do you need this tutorial? |
|---|---|
| Get your first Bird ID certificate | No. Use the phone app or the web portal |
| Log in to sites with your certificate in Firefox | Yes |
| Sign documents on a site that needs its own signing program | Yes, plus that program (see [Scope](#scope)) |
| Renew, or issue another certificate online | Maybe. See below |
| Use or issue a certificate on a USB token or smart card | No. For a StarSign token, see `safesign-distrobox-tutorial.md` |

### Issuing a certificate

Bird ID is a cloud certificate. It is issued in Soluti's phone app or web portal, not by the desktop assistant.

1. Buy the certificate and complete the identity check.
2. Issue it in the Bird ID app alone, or in the [Bird ID portal](https://painel.birdid.com.br) together with the app.
3. Come back here and follow the tutorial to use it on your computer.

Until the certificate is issued, no token will appear in Firefox. That doesn't mean the setup is broken.

**Renewals and additional certificates:** Soluti's online process accepts an active Bird ID to renew it, or to issue a new A1 or A3 certificate. For a new one, the active certificate must be a personal one (Pessoa Física) in the same person's name. Start before the current one expires, because an expired certificate isn't accepted.

Soluti's page doesn't say whether this process supports Linux:

- If the site asks for the code from your phone, any browser should do.
- If it asks for a certificate from the computer, try the box's Firefox first.
- If it needs a Windows program, this setup won't be enough.

For an A1, ask Soluti whether it can be issued from Linux before you pay.

### Regular use

Once the certificate is issued, the desktop assistant makes it look like a physical token to programs on your computer. This tutorial connects that virtual token to a Firefox in the same box:

1. Set up the box, the assistant and Firefox once.
2. After that, open the assistant, then the box's Firefox, and choose your certificate when a site asks for it.

Keep your phone at hand, because Bird ID may ask for the code shown in the app.

## Why Firefox runs in the box

A Firefox outside the box would reach Bird ID through p11-kit, and Bird ID's library doesn't work that way:

- p11-kit can't load it, because the library doesn't declare that it needs the system maths library.
- From Ubuntu 24.04 on, programs that load it get p11-kit's own module instead of Bird ID's. That affects Firefox too, so the box must stay on **22.04**.

## 1. Create the box and install Bird ID

You need `distrobox` and `podman` on the host.

**SELinux is assumed to be disabled or permissive.** This matters mostly on Fedora, where it is enforcing by default. Check with `getenforce`. If it says `Enforcing`, the script warns you but goes on: this setup wasn't tested that way, and SELinux may block the box or the programs in it.

On the host:

```bash
distrobox create --name birdid --image docker.io/library/ubuntu:22.04
distrobox enter birdid
```

Inside the box:

```bash
sudo apt update
sudo apt install -y wget gnupg libnss3 libgbm1 libasound2
wget -P /tmp https://s3-sa-east-1.amazonaws.com/repo.birdid.com.br/tokenvirtual/stable/linux/x64/birdID-Desktop.deb
sudo apt install -y /tmp/birdID-Desktop.deb
distrobox-export --app "$(grep -rli birdid /usr/share/applications | head -1)"
ls /opt/Assistente-Desktop-BirdID/resources/extraResources/linux/x64/vault-pkcs11.so
```

The `ls` should print the library's path. Soluti has moved it before: if it fails, run `find /opt -name vault-pkcs11.so` and use that path in step 4.

## 2. Install Firefox in the box

Still inside the box, install Firefox ESR from Mozilla's repository. Ubuntu's own `firefox` package only installs a Snap, which generally won't work in a box.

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

# Run Firefox through X11 (see below)
printf '%s\n' '#!/bin/sh' 'GDK_BACKEND=x11 exec /usr/bin/firefox-esr "$@"' | sudo tee /usr/local/bin/firefox-esr
sudo chmod 755 /usr/local/bin/firefox-esr

# Don't offer to become the default browser (see below)
sudo mkdir -p /etc/firefox/policies
echo '{"policies":{"DontCheckDefaultBrowser":true,"UserMessaging":{"SkipOnboarding":true}}}' \
  | sudo tee /etc/firefox/policies/policies.json

# Use a separate profile
mkdir -p ~/.local/share/birdid-setup/firefox-profile
distrobox-export --app firefox-esr --extra-flags "--profile $HOME/.local/share/birdid-setup/firefox-profile"
exit
```

The box shares your home folder, so without a separate profile this Firefox would use the same one as a regular Firefox on the host or in another box. Always open it from the menu entry: running `firefox-esr` by hand in the box skips this setting.

Firefox runs through X11 because Ubuntu 22.04's Wayland library is too old for newer desktops, such as GNOME 48. Without this, it crashes as soon as you scroll with a mouse wheel.

The box shares your home folder, so making this Firefox the default browser would change it for your whole desktop. The policy turns off Firefox's offer to do that. Don't accept it in Firefox's settings either.

This browser doesn't update with your host. Update it regularly with `distrobox upgrade birdid`.

## 3. Register

Open **Assistente-Desktop-BirdID (on birdid)** from your host menu and register it with your Bird ID account. Your certificate must already be [issued](#issuing-a-certificate).

Do this before step 4. Until an account is registered, Firefox refuses Bird ID's library, even with the right path: with no token to show, the library returns an error instead of an empty list.

## 4. Load Bird ID in Firefox

1. Open **Firefox (on birdid)** from your host menu.
2. Go to **Settings → Privacy & Security → Security Devices → Load**.
3. Name the module `Bird ID`, type or paste this path in the file name field and click **OK**. Don't use **Browse**: it may not show the box's files.

```text
/opt/Assistente-Desktop-BirdID/resources/extraResources/linux/x64/vault-pkcs11.so
```

Check that your token appears. Then try a site that asks for a certificate: only a real login proves that signing works.

## Troubleshooting

- **Firefox can't load or add the module:** most likely no account is registered yet (step 3). If one is, check that the path exists in the box.
- **Firefox closes by itself when you scroll:** it is running through Wayland. Run `birdid-setup.sh` again, or repeat the X11 commands in step 2, then open Firefox from the menu entry.
- **The token is missing:** check that the certificate has been issued and that the assistant is open and registered, then fully restart Firefox.
- **Security Devices shows "PKCS#11 Kit" instead of Bird ID:** the box isn't Ubuntu 22.04. Recreate it.

## Remove

This deletes the box and its Firefox profile, including bookmarks and saved passwords. On the host:

```bash
distrobox rm birdid
rm -r ~/.local/share/birdid-setup
rm -r ~/vault    # Bird ID's settings and log
```

## Scope

This covers certificate access in the box's Firefox only. Signing programs that some sites ask for, such as Web PKI, need their own setup, which is easiest in the same box.

## References

- [Soluti: Bird ID support and downloads](https://soluti.com.br/duvidas-e-suporte/suporte-certificado-em-nuvem/)
- [Soluti: Bird ID products (app, portal and desktop assistant)](https://manuais.soluti.com.br/manual-de-produtos/certificados-digitais/utilizacao/produtos-bird-id)
- [Soluti: online issuance and renewal](https://manuais.soluti.com.br/emissao-online/manual-emissao-online)
- [Bird ID issuance manual (hosted by TRT3)](https://portal.trt3.jus.br/internet/servicos/pje/pje-em-casa-1/downloads/manual-certificado-birdid-emissao.pdf)
- [Mozilla: Install Firefox on Linux](https://support.mozilla.org/en-US/kb/install-firefox-linux)
