# Overlay this branch's cgroup delegation onto an already published box-dind
# image, so the fix can be checked end to end without rebuilding the whole
# image chain. Built by experiments/issue-139/build-candidate.sh.
ARG BASE_IMAGE=konard/box-dind:2.10.2
FROM ${BASE_IMAGE}

USER root
COPY ubuntu/24.04/dind/dind-entrypoint.sh /usr/local/bin/dind-entrypoint.sh
COPY ubuntu/24.04/dind/dind-cgroup-setup.sh /usr/local/sbin/box-dind-cgroup-setup
RUN chmod 0755 /usr/local/bin/dind-entrypoint.sh /usr/local/sbin/box-dind-cgroup-setup && \
    printf '%s\n' 'box ALL=(root) NOPASSWD: /usr/local/sbin/box-dind-cgroup-setup delegate' \
      >>/etc/sudoers.d/box-dind && \
    visudo -cf /etc/sudoers.d/box-dind
USER box
