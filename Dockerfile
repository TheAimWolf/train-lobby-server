FROM debian:13-slim AS godot
ARG GODOT_VERSION=4.7.1-stable
ARG GODOT_SHA512=4ccdab7a48eeccbe8819a2fc1f6262f8d72065d98601bcb3743fcbd7ebd39f373758a788ee3293a05ec5b2c48538266c437404312e372225cd2df273945a2de9
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip
RUN curl -fsSL -o /godot.zip \
    "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_linux.x86_64.zip" \
 && echo "${GODOT_SHA512}  /godot.zip" | sha512sum -c - \
 && unzip -q /godot.zip -d /unpacked \
 && install -m 755 /unpacked/Godot_v* /godot

FROM debian:13-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends libfontconfig1 \
 && rm -rf /var/lib/apt/lists/*
COPY --from=godot /godot /usr/local/bin/godot
WORKDIR /app
COPY project.godot ./
COPY server ./server
COPY tests ./tests
# Godot reads the project once, so that nothing has to be written in here later.
RUN HOME=/tmp/build godot --headless --path /app --import \
 && rm -rf /tmp/build \
 && chmod -R a+rX /app
# Godot keeps its own files under HOME; it needs none of them again.
ENV HOME=/tmp LOBBY_PORT=24650 LOBBY_DATA=/data
RUN install -d -o 10001 -g 10001 -m 700 /data
LABEL org.opencontainers.image.source=https://github.com/TheAimWolf/train-lobby-server
USER 10001:10001
VOLUME /data
EXPOSE 24650/udp
CMD ["godot", "--headless", "--path", "/app", "--script", "res://server/main.gd"]
