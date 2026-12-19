ARG ESSENTIALS_IMAGE=konard/box-essentials:latest
FROM ${ESSENTIALS_IMAGE}
# Build: docker build -f ubuntu/24.04/r/Dockerfile --build-arg ESSENTIALS_IMAGE=box-essentials -t box-r .

# R box: R statistical language
# Built on top of essentials-box (inherits JS, git, gh, glab, dev libraries)

USER root

COPY ubuntu/24.04/common.sh /tmp/common.sh
COPY ubuntu/24.04/r/install.sh /tmp/install.sh
RUN install -Dm644 /tmp/common.sh /usr/local/share/box/common.sh && \
    chmod +x /tmp/install.sh /tmp/common.sh && \
    bash /tmp/install.sh && \
    rm -f /tmp/install.sh /tmp/common.sh && \
    apt-get clean && rm -rf /var/lib/apt/lists/*

USER box
WORKDIR /home/box

SHELL ["/bin/bash", "-c"]
CMD ["/bin/bash"]
