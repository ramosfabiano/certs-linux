# Brazilian Digital Certificates on Linux

Setup scripts and tutorials for personal use.

These make ICP-Brasil digital certificates work on Linux, to log in to sites
such as gov.br. Each script uses [Distrobox](https://distrobox.it) to create a
 container box with the certificate's driver and its own Firefox, so the
driver isn't installed on the host.

The scripts ask before changing anything and are safe to run again. Read the
tutorial first: it says what was tested, what wasn't, and how to do the same
steps by hand.


## A3 token (GD StarSign / SafeSign)

For a certificate stored on a USB token. **Works:** tested with a real token.

`./safesign-setup.sh`

Tutorial: [safesign-distrobox-tutorial.md](safesign-distrobox-tutorial.md)


## Bird ID (Soluti)

For a certificate stored in Soluti's cloud. **Not proven yet:** it installs, but
was never tested with a Bird ID account.

`./birdid-setup.sh`

Tutorial: [birdid-distrobox-tutorial.md](birdid-distrobox-tutorial.md)
