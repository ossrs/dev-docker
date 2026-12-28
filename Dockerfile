ARG ARCH
FROM ${ARCH}ubuntu:26.04

ARG BUILDPLATFORM
ARG TARGETPLATFORM
ARG TARGETARCH
ARG JOBS=2
RUN echo "BUILDPLATFORM: $BUILDPLATFORM, TARGETPLATFORM: $TARGETPLATFORM, TARGETARCH: $TARGETARCH, JOBS: $JOBS"

# https://serverfault.com/questions/949991/how-to-install-tzdata-on-an-ubuntu-docker-image
ENV DEBIAN_FRONTEND=noninteractive

# To use if in RUN, see https://github.com/moby/moby/issues/7281#issuecomment-389440503
SHELL ["/bin/bash", "-c"]

RUN apt-get update && apt-get install -y --no-install-recommends \
        curl gdb git gcc g++ make patch unzip perl python3 \
        autoconf automake libtool pkg-config cmake tcl nasm \
        libasan8 libopus-dev libmp3lame-dev libssl-dev golang-go net-tools \
    && rm -rf /var/lib/apt/lists/*

# Build SRT 1.5.7 shared library and headers for developer tools such as srs-bench.
ADD srt-1.5.7.tar.gz /tmp
RUN cd /tmp/srt-1.5.7 && \
    cmake -S . -B build \
        -DCMAKE_INSTALL_PREFIX=/usr/local \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DENABLE_APPS=OFF \
        -DENABLE_TESTING=OFF \
        -DENABLE_SHARED=ON \
        -DENABLE_STATIC=OFF \
        -DENABLE_CXX11=OFF \
        -DUSE_OPENSSL_PC=ON && \
    cmake --build build -j"${JOBS}" && \
    cmake --install build && \
    ldconfig && \
    printf '#include <srt/srt.h>\nint main(void) { srt_startup(); srt_cleanup(); return 0; }\n' > /tmp/test_srt.c && \
    gcc /tmp/test_srt.c -L/usr/local/lib -lsrt -lcrypto -o /tmp/test_srt && \
    /tmp/test_srt && \
    rm -f /tmp/test_srt /tmp/test_srt.c && \
    mkdir -p /usr/local/share/doc/srt && \
    cp LICENSE README.md /usr/local/share/doc/srt/ && \
    cd / && rm -rf /tmp/srt-1.5.7

# Build x264 from pinned stable commit b35605ac (0.165.3222).
# x264 has no release tags; its stable branch is the release channel.
ADD x264-b35605ac.tar.gz /tmp
RUN cd /tmp/x264-b35605ace3ddf7c1a5d67a2eb553f034aef41d55 && \
    ./configure --prefix=/usr/local --enable-shared --enable-pic --disable-cli \
        --extra-cflags="-Wno-unused-function -Wno-discarded-qualifiers -Wno-dangling-pointer -Wno-array-bounds" && \
    make -j"${JOBS}" && make install && \
    mkdir -p /usr/local/share/doc/x264 && \
    cp COPYING /usr/local/share/doc/x264/ && \
    cd / && rm -rf /tmp/x264-b35605ace3ddf7c1a5d67a2eb553f034aef41d55

# Build FFmpeg 7.1.6 LTS shared libraries and CLI.
# GPLv2+ via x264; no nonfree codecs (native AAC, no FDK).
ADD ffmpeg-7.1.6.tar.gz /tmp
RUN cd /tmp/ffmpeg-7.1.6 && \
    sed -i -e 's/\$18/0x18/' -e 's/\$28/0x28/' -e 's/\$10/0x10/' libswscale/x86/yuv2yuvX.asm && \
    export PKG_CONFIG_PATH=/usr/local/lib/pkgconfig:${PKG_CONFIG_PATH:-} && \
    ./configure \
        --prefix=/usr/local \
        --enable-shared \
        --disable-static \
        --disable-doc \
        --disable-ffplay \
        --disable-autodetect \
        --enable-gpl \
        --disable-nonfree \
        --enable-libopus \
        --enable-libx264 \
        --enable-libmp3lame && \
    printf '\nCFLAGS += -Wno-declaration-after-statement -Wno-format-truncation -Wno-stringop-overflow -Wno-array-bounds -Wno-array-parameter -Wno-deprecated-declarations -Wno-int-in-bool-context -Wno-unused-but-set-variable -Wno-unused-variable\n' >> ffbuild/config.mak && \
    make -j"${JOBS}" && \
    make install && \
    mkdir -p /usr/local/share/doc/ffmpeg && \
    cp LICENSE.md COPYING.GPLv2 COPYING.LGPLv2.1 /usr/local/share/doc/ffmpeg/ && \
    cd / && rm -rf /tmp/ffmpeg-7.1.6 && \
    ldconfig && \
    ffmpeg -version | head -n 1 | grep -q 'ffmpeg version 7.1.6' && \
    ffmpeg -L 2>/dev/null | grep 'GNU General Public License' >/dev/null && \
    ! ffmpeg -L 2>/dev/null | grep 'nonfree parts compiled in' >/dev/null && \
    ffmpeg -hide_banner -encoders 2>/dev/null | grep libx264 >/dev/null && \
    ffmpeg -hide_banner -encoders 2>/dev/null | grep ' aac ' >/dev/null && \
    ffprobe -version | head -n 1 | grep -q 'ffprobe version 7.1.6'
