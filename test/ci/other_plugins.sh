#!/bin/sh
# Installs two widely used plugins next to ours in the CI's Redmine (job "other-plugins"), so the suite
# also runs with them: AlphaNodes Additionals and Additional Tags, whose tags the cards show. Pinned
# versions, checked by SHA-256. Run from the Redmine folder, before bundle install and the migrations.
set -eu
install() { # install <name> <version> <sha256>
  wget -q -O "/tmp/$1.tar.gz" "https://github.com/AlphaNodes/$1/archive/refs/tags/$2.tar.gz"
  echo "$3  /tmp/$1.tar.gz" | sha256sum -c -
  mkdir -p "plugins/$1"
  tar -xzf "/tmp/$1.tar.gz" -C "plugins/$1" --strip-components=1
}
install additionals 4.6.0 617a55028397fd70d591271760b1da312d7fc7e07d024da43491230fafc797d4
install additional_tags 4.6.0 119bb0f6b93f02b4b9621a2fe7350bd2f6366b574ca3632311c3e5461bce6e20
