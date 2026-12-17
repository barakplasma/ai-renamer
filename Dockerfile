# ai-renamer in a container, with ImageMagick (HEIC and AVIF), ffmpeg and
# poppler for photos, videos and PDFs.
#
#   docker build -t ai-renamer .
#   docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/files" \
#     -v ai-renamer-home:/home/ai-renamer ai-renamer /files --provider openai
#
# The default target builds from source. CI builds --target prebuilt from the
# release binaries in dist/linux-amd64 and dist/linux-arm64.

FROM debian:trixie-slim AS build
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates clang curl libcurl4-openssl-dev libssl-dev make perl \
    && rm -rf /var/lib/apt/lists/*
COPY ci/install-bend.sh /tmp/install-bend.sh
RUN sh /tmp/install-bend.sh /opt/bend
ENV BEND_HOME=/opt/bend PATH=/opt/bend/bin:$PATH BEND_NO_TELEMETRY=1
WORKDIR /src
COPY . .
RUN make .build/ai-renamer

FROM debian:trixie-slim AS runtime
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates libcurl4t64 libssl3t64 ffmpeg poppler-utils \
       imagemagick libheif-plugin-libde265 libheif-plugin-dav1d \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /home/ai-renamer /files && chmod 1777 /home/ai-renamer
# Settings go to ~/ai-renamer.json and undo journals to ~/.local/state/ai-renamer,
# so keep /home/ai-renamer in a volume to undo a run later.
ENV HOME=/home/ai-renamer
WORKDIR /files
ENTRYPOINT ["ai-renamer"]
CMD ["--help"]

FROM runtime AS prebuilt
ARG TARGETARCH
COPY dist/linux-${TARGETARCH}/ai-renamer /usr/local/bin/ai-renamer

FROM runtime AS from-source
COPY --from=build /src/.build/ai-renamer /usr/local/bin/ai-renamer
