ARG ALPINE_VERSION=3.24
ARG UPSTREAM_RELEASE_TAG=v17

FROM alpine:${ALPINE_VERSION} AS build
ARG UPSTREAM_RELEASE_TAG

# Alpine's jose has no ML-KEM, so tang v17 builds its no-op PQC path: no openssl-dev needed.
# If a later jose adds ML-KEM, meson requires libcrypto and this build fails loudly.
RUN apk add --no-cache build-base meson ninja-build pkgconf curl tar jose-dev llhttp-dev && \
    mkdir /src && \
    curl -fsSL "https://github.com/latchset/tang/archive/refs/tags/${UPSTREAM_RELEASE_TAG}.tar.gz" | tar xz --strip 1 -C /src

WORKDIR /src

# werror=false: v17 sets werror=true and its test-keys.c fails GCC 15's -Wformat-overflow
# under -O3 (a test binary we never run); tangd itself is unaffected.
RUN meson setup build --prefix=/usr --libexecdir=libexec --buildtype=release -Dwerror=false && \
    meson compile -C build && \
    DESTDIR=/out meson install -C build

FROM alpine:${ALPINE_VERSION}

LABEL maintainer="Jan Collijs"

ENV PORT=8080
ENV JWKDIR=/var/db/tang

RUN addgroup -S -g 1000 tang && \
    adduser -S -D -H -u 1000 -G tang tang && \
    apk upgrade --no-cache && \
    apk add --no-cache jose llhttp tini && \
    mkdir -p /var/db/tang && \
    chown tang:tang /var/db/tang

COPY --from=build /out/usr/ /usr/
COPY entrypoint.sh /usr/local/bin/entrypoint.sh

USER tang

VOLUME /var/db/tang
EXPOSE 8080

# tangd as PID 1 ignores SIGTERM; tini forwards it so a stop takes no 10 s kill timeout
ENTRYPOINT ["/sbin/tini", "--", "/usr/local/bin/entrypoint.sh"]
