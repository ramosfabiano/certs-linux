# Brazilian Digital Certificates on Linux

Setup scripts and tutorials for personal use.

These make ICP-Brasil digital certificates work on Linux, to log in to sites
such as gov.br. Each script uses [Distrobox](https://distrobox.it) to create a
container box with the certificate's driver and its own Firefox, so the
driver isn't installed on the host.

Once set up, it integrates cleanly with the rest of the system. Daily use is seamless, though a dedicated browser available in the usual application menu -
"**Firefox (on safesign)"** - for sites that ask for a certificate.


## A3 token (GD StarSign / SafeSign)

For a certificate stored on a USB token. **Works:** tested with a real token
on Debian 13 and Fedora 45.

`bash -c "$(wget -qO- https://raw.githubusercontent.com/ramosfabiano/certs-linux/main/safesign-setup.sh)"`

Docs: [safesign-distrobox-tutorial.md](safesign-distrobox-tutorial.md)


## Bird ID (Soluti)

For a certificate stored in Soluti's cloud. **Not proven yet:** it installs, but
was never tested with a Bird ID account.

`bash -c "$(wget -qO- https://raw.githubusercontent.com/ramosfabiano/certs-linux/main/birdid-setup.sh)"`

Docs: [birdid-distrobox-tutorial.md](birdid-distrobox-tutorial.md)
