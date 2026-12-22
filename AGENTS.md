# Working on PVS Watch

Start with [README.md](README.md), [CONTRIBUTING.md](CONTRIBUTING.md) and, for the
iPhone and Mac apps, [apple/README.md](apple/README.md).

## Building the Apple apps

The maintainer's Apple builds, signed or not, run on one designated build Mac,
never on a laptop. Its name is in the maintainer's private instructions; ask if
you don't have it, and don't write it in this public repository. Over SSH its
login keychain is locked, so run signed builds and `apple/scripts/testflight.sh`
from its logged-in desktop session.

Contributors can build on any Mac with Xcode, using their own
`apple/Local.xcconfig`.
