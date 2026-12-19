# syntax=docker/dockerfile:1
#
#   target base    (default) Debian slim + ssh + headless Chromium (`shot`) + the setup tooling. About 1 GB with Chromium.
#   target desktop base + XFCE in the browser (VNC + noVNC). Start it with DESKTOP=1.
#
# No development tools are baked in: list them in tools.conf and run `sudo devbox-setup`.
FROM debian:trixie-slim AS base
ARG DEBIAN_FRONTEND=noninteractive
# WITH_SHOT=0 leaves out Chromium and the CJK/emoji fonts (about 600 MB less; `shot` then says it cannot run)
ARG WITH_SHOT=1
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      openssh-server sudo tini bash ca-certificates curl wget git less nano vim-tiny jq unzip zip xz-utils bzip2 \
      procps iproute2 iptables iputils-ping bind9-dnsutils locales tzdata rsync file gnupg util-linux \
 && if [ "$WITH_SHOT" = 1 ]; then \
      apt-get install -y --no-install-recommends chromium fonts-noto-cjk fonts-noto-color-emoji; \
    fi \
 && sed -i 's/^# *\(en_US.UTF-8\|zh_CN.UTF-8\) /\1 /' /etc/locale.gen && locale-gen \
 && rm -rf /var/lib/apt/lists/* /etc/ssh/ssh_host_* \
 && mkdir -p /run/sshd /etc/ssh/authorized /etc/devbox /var/lib/devbox /opt/devbox

ENV LANG=en_US.UTF-8

COPY lib/lib.sh /usr/local/lib/devbox/lib.sh
COPY recipes/ /usr/local/lib/devbox/recipes/
COPY bin/ai-apt bin/devbox-entrypoint /usr/local/sbin/
COPY bin/shot bin/xshot bin/devbox-setup /usr/local/bin/
COPY config/sshd_config /etc/ssh/sshd_config
COPY config/sudoers-ai /etc/sudoers.d/20-ai
COPY config/devbox-profile.sh /etc/profile.d/devbox.sh
RUN chmod 0440 /etc/sudoers.d/20-ai \
 && chmod 755 /usr/local/sbin/ai-apt /usr/local/sbin/devbox-entrypoint /usr/local/bin/shot /usr/local/bin/xshot /usr/local/bin/devbox-setup \
 && ln -s /usr/local/sbin/ai-apt /usr/local/bin/ai-apt \
 && printf '\n[ -r /etc/profile.d/devbox.sh ] && . /etc/profile.d/devbox.sh\n' >>/etc/bash.bashrc \
 && visudo -c

EXPOSE 22
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/sbin/devbox-entrypoint"]

FROM base AS desktop
ARG DEBIAN_FRONTEND=noninteractive
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      xfce4 xfce4-terminal mousepad dbus-x11 xdg-utils firefox-esr \
      tigervnc-standalone-server tigervnc-tools novnc websockify \
 && rm -rf /var/lib/apt/lists/*
COPY bin/devbox-desktop /usr/local/sbin/devbox-desktop
RUN chmod 755 /usr/local/sbin/devbox-desktop
EXPOSE 6080
