FROM cm2network/steamcmd:root

LABEL org.opencontainers.image.source="https://github.com/Spirit1998HD/the-isle-evrima-server" \
      org.opencontainers.image.authors="https://github.com/Spirit1998HD" \
      maintainer="https://github.com/Spirit1998HD"

ENV DEBIAN_FRONTEND=noninteractive \
    TZ="UTC" \
    STEAM_BRANCH="evrima" \
    UPDATE_ON_START="false" \
    SERVER_PORT="7777" \
    SERVER_EXTRA_ARGS="" \
    EOS_CLIENT_ID="xyza7891gk5PRo3J7G9puCJGFJjmEguW" \
    EOS_CLIENT_SECRET="pKWl6t5i9NJK8gTpVlAxzENZ65P8hYzodV8Dqe5Rlc8"

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        jq \
        procps \
        tzdata \
        xdg-user-dirs \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /home/steam/server \
    && chown -R 1000:1000 /home/steam/server

COPY --chmod=0755 entrypoint.sh /home/steam/entrypoint.sh

USER steam
WORKDIR /home/steam

ENTRYPOINT ["/home/steam/entrypoint.sh"]
