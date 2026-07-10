# Beszel agent for Intel Xe / Core Ultra iGPUs.
# The stock intel image ships intel_gpu_top, which only supports the legacy
# i915 driver and fails on the new "xe" driver (Panther Lake and newer).
# nvtop reads the xe GPU correctly, so we add it and Beszel auto-selects it.
FROM henrygd/beszel-agent-intel:edge

RUN echo "https://dl-cdn.alpinelinux.org/alpine/edge/testing" >> /etc/apk/repositories \
 && apk update \
 && apk add --no-cache nvtop \
 && rm -rf /var/cache/apk/*
