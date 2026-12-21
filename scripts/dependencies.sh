#!/usr/bin/env bash
set -eu
sudo apt-get update
sudo apt-get install -y build-essential clang flex bison g++ gawk gcc-multilib \
    g++-multilib gettext git libncurses-dev libssl-dev python3 python3-setuptools \
    python3-pyelftools rsync swig unzip zlib1g-dev file wget curl jq time \
    libelf-dev libtool pkg-config libfuse-dev liblzma-dev libzstd-dev \
    dosfstools mtools u-boot-tools e2fsprogs xz-utils pigz android-sdk-libsparse-utils
