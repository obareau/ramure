#!/bin/sh
# Fabrique build/ramure_<version>_all.deb. Demande seulement python3 et dpkg-deb.
set -eu
umask 022
cd "$(dirname "$0")"
version=$(python3 -c 'import re; print(re.search(r"VERSION = \"(.+?)\"", open("ramure/__init__.py").read())[1])')
id=io.github.obareau.ramure
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
chmod 755 "$root"
share=$root/usr/share

install -Dm755 packaging/ramure "$root/usr/bin/ramure"
install -d "$share/ramure/ramure/data"
install -m644 ramure/*.py "$share/ramure/ramure/"
python3 guide.py "$share/ramure/ramure/data/guide"
install -Dm644 ../docs/icone.png "$share/icons/hicolor/256x256/apps/$id.png"
ln -s "../../../icons/hicolor/256x256/apps/$id.png" "$share/ramure/ramure/data/ramure.png"
install -Dm644 packaging/$id.desktop "$share/applications/$id.desktop"
install -Dm644 packaging/ramure.xml "$share/mime/packages/ramure.xml"
install -Dm644 ../LICENSE "$share/doc/ramure/copyright"

install -d "$root/DEBIAN"
cat > "$root/DEBIAN/control" <<C
Package: ramure
Version: $version
Section: editors
Priority: optional
Architecture: all
Depends: python3 (>= 3.12), python3-pyqt6, python3-pyqt6.qtmultimedia, python3-pyqt6.qtsvg, fonts-dejavu-mono, ffmpeg, libglib2.0-bin
Recommends: qt6-image-formats-plugins, qt6-wayland, qt6-translations-l10n
Installed-Size: $(du -sk "$root/usr" | cut -f1)
Maintainer: Ramure <obareau@users.noreply.github.com>
Homepage: https://github.com/obareau/ramure
Description: cartes mentales qui donnent envie d'écrire
 Ramure dessine des cartes mentales au clavier : idées, accolades, flèches,
 images, sons, notes. Elle ouvre et enregistre les mêmes fichiers .ramure que
 la version Mac, et échange avec Freeplane, OPML et Markdown.
C
cat > "$root/DEBIAN/postinst" <<'C'
#!/bin/sh
set -e
if [ "$1" = configure ]; then py3compile -p ramure /usr/share/ramure || true; fi
C
cat > "$root/DEBIAN/prerm" <<'C'
#!/bin/sh
set -e
py3clean -p ramure || true
C
chmod 755 "$root/DEBIAN/postinst" "$root/DEBIAN/prerm"
chmod -R go-w "$root/usr"
mkdir -p build
dpkg-deb --root-owner-group -b "$root" "build/ramure_${version}_all.deb"
