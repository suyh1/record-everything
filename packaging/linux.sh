#!/usr/bin/env bash
set -euo pipefail
arch=$(dpkg --print-architecture)
case "$arch" in amd64) flutter_arch=x64 ;; arm64) flutter_arch=arm64 ;; *) exit 1 ;; esac
root=$(mktemp -d)
app=$root/opt/record-everything
mkdir -p "$app" "$root/DEBIAN" "$root/usr/bin" "$root/usr/share/applications" dist
cp -a "build/linux/$flutter_arch/release/bundle/." "$app/"
install -Dm644 LICENSE "$root/usr/share/doc/record-everything/copyright"
install -Dm644 android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png "$root/usr/share/icons/hicolor/192x192/apps/record-everything.png"

# libepoxy opens the GLES dispatch library at runtime. It has no DT_NEEDED
# entry for ldd to find. libGLdispatch itself is supplied by the OS's libgl1.
gles=$(dpkg-query -L libgles2 | awk '/\/libGLESv2\.so\.2$/ {print}')
install -m644 "$gles" "$app/lib/libGLESv2.so.2"
install -Dm644 /usr/share/doc/libgles2/copyright "$root/usr/share/doc/record-everything/licenses/libgles2"

# Scan all Flutter and SQLite ELF files before adding private toolkit libraries.
mapfile -t roots < <(find "$app/lib" -type f -name '*.so*')
for elf in "$app/record_everything" "${roots[@]}"; do
  LD_LIBRARY_PATH="$app/lib" ldd "$elf" | awk '
    $2 == "=>" && $3 == "not" { print "Missing " $1 > "/dev/stderr"; exit 1 }
    $2 == "=>" && $3 ~ /^\// { print $3 }
  '
done > "$root/elf-list"
sort -u "$root/elf-list" -o "$root/elf-list"
while IFS= read -r path; do
  case "$path" in "$app"/*) continue ;; esac
  name=$(basename "$path")
  # glibc and the graphics driver interface belong to the OS/driver pair.
  case "$name" in ld-linux*|libc.so.*|libm.so.*|libdl.so.*|libpthread.so.*|librt.so.*|libresolv.so.*|libGL*.so.*|libEGL*.so.*|libdrm*.so.*|libgbm.so.*) continue ;; esac
  cp -L "$path" "$app/lib/$name"
  package=$(dpkg-query -S "$path" 2>/dev/null || dpkg-query -S "$(realpath "$path")" 2>/dev/null || dpkg-query -S "*/$name")
  package=${package%%:*}
  install -Dm644 "/usr/share/doc/$package/copyright" "$root/usr/share/doc/record-everything/licenses/$package"
done < "$root/elf-list"
rm "$root/elf-list"
install -Dm644 /usr/share/glib-2.0/schemas/gschemas.compiled "$app/schemas/gschemas.compiled"

cat > "$root/usr/bin/record-everything" <<'SH'
#!/bin/sh
export LD_LIBRARY_PATH="/opt/record-everything/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export GSETTINGS_SCHEMA_DIR=/opt/record-everything/schemas
exec /opt/record-everything/record_everything "$@"
SH
chmod 755 "$root/usr/bin/record-everything"
cat > "$root/usr/share/applications/record-everything.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Record Everything
Exec=record-everything
Icon=record-everything
Categories=Office;
Terminal=false
DESKTOP
cat > "$root/DEBIAN/control" <<CONTROL
Package: record-everything
Version: $VERSION
Architecture: $arch
Maintainer: suyh1 <suyh1@users.noreply.github.com>
Section: utils
Priority: optional
Depends: libc6 (>= 2.35), libegl1, libgl1
Description: Offline personal library for books, films, shows and games
CONTROL
dpkg-deb --root-owner-group --build "$root" "dist/record-everything-${VERSION}-linux-${arch}.deb"
