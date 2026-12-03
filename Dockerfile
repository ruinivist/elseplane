FROM --platform=$BUILDPLATFORM debian:bookworm-slim AS web
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl git make unzip xz-utils \
    && rm -rf /var/lib/apt/lists/*
RUN git clone --depth 1 --branch 3.50.1 https://github.com/flutter/flutter.git /opt/flutter \
    && test "$(git -C /opt/flutter rev-parse HEAD)" = ae9b586f34a8443573f82ef57c3bf914a908cbf7
ENV PATH="/opt/flutter/bin:${PATH}" \
    FLUTTER_SUPPRESS_ANALYTICS=true
RUN flutter precache --web
WORKDIR /src
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get --enforce-lockfile
COPY Makefile analysis_options.yaml ./
COPY assets/ assets/
COPY lib/ lib/
COPY web/ web/
ARG GIT_SHA=
RUN make build GITHUB_SAME_ORIGIN=true GIT_SHA="$GIT_SHA" \
    && rm build/web/_headers

FROM ghcr.io/ruinivist/go-token-mediator:main@sha256:7667864352f73553211abebc9143a6683c7293ce56c2435b56a4f58f249c6e2a AS mediator
FROM caddy:2-alpine@sha256:003a97808e781aa9f7e75cc2f43d34d461099031faf5e20faefb9f61126836f0 AS caddy

FROM debian:bookworm-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && install -d -o 65532 -g 65532 -m 0700 /var/lib/token-mediator /var/lib/caddy \
    && mkdir -p /etc/token-mediator /etc/caddy/tls
ENV CONFIG_PATH=/etc/token-mediator/config.json \
    XDG_DATA_HOME=/var/lib/caddy \
    XDG_CONFIG_HOME=/var/lib/caddy
COPY --from=mediator /token-mediator /usr/local/bin/token-mediator
COPY --from=caddy /usr/bin/caddy /usr/local/bin/caddy
COPY --from=web /src/build/web/ /srv/elseplane/
COPY deploy/docker/Caddyfile /etc/caddy/Caddyfile
COPY --chmod=0755 deploy/docker/entrypoint.sh /usr/local/bin/elseplane-entrypoint
USER 65532:65532
EXPOSE 8443
ENTRYPOINT ["/usr/local/bin/elseplane-entrypoint"]
