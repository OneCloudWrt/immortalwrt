#!/usr/bin/env bash
set -eu
sudo apt-get update
sudo apt-get install -y build-essential gawk gettext libncurses-dev libssl-dev \
    git python3 python3-setuptools rsync unzip file wget curl jq zstd \
    qemu-user bsdextrautils dosfstools mtools u-boot-tools e2fsprogs xz-utils pigz android-sdk-libsparse-utils
