#!/bin/bash
# Builds and installs the packages from aur_packages.txt, each at its pinned
# commit. Then checks that every package we asked for is really installed, and
# prints the result for the workflow, which can't see exit codes from the VM.

here=$(dirname "$(readlink -f "$0")")
build=/var/tmp/aur
failed=()
names=()

install -d -o builduser "$build"

while read -r name commit; do
  case $name in ''|'#'*) continue ;; esac
  names+=("$name")
  # OpenLDAP 2.4 doesn't build with OpenSSL 4, so use the openssl-1.1 package
  if [ "$name" = libldap24 ]; then
    echo 'CPPFLAGS+=" -I/usr/include/openssl-1.1"; LDFLAGS+=" -L/usr/lib/openssl-1.1"' > ~builduser/.makepkg.conf
  else
    rm -f ~builduser/.makepkg.conf
  fi
  echo " > Building $name from the AUR"
  su builduser -s /bin/bash -c '
    set -e
    export MAKEFLAGS="-j$(nproc)"
    cd "$1"
    git clone -q "https://aur.archlinux.org/$2.git"
    cd "$2"
    git checkout -q "$3"
    if [ -d keys/pgp ]; then gpg -q --import keys/pgp/*.asc; fi
    # Try the downloads a few times, so a server that is briefly down does not fail the build
    for try in 1 2 3 4 5; do
      makepkg --noconfirm --verifysource && break
      sleep 60
    done
    makepkg --noconfirm --nocheck -si
  ' builduser "$build" "$name" "$commit" </dev/null || failed+=("$name")
  rm -rf "${build:?}/$name"
done < "$here/aur_packages.txt"

rm -rf "$build"

missing=$(pacman -T $(cat /root/Requested_Packages) "${names[@]}" libc++)
if [ -z "$missing" ] && [ ${#failed[@]} -eq 0 ]; then
  echo "RootFS package check: OK"
else
  echo "RootFS package check: FAILED"
  echo "Not installed:" $missing
  echo "AUR builds that failed: ${failed[*]}"
fi
