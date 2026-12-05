FROM debian:stable AS base

# DEBIAN_FRONTEND inline so it doesn't persist into runtime environment.
# sudo and make are needed before setup.sh's own apt step: the first bootstrap
# step stows via the repo Makefile and apt-installs stow through sudo; curl,
# git, and ca-certificates back the bootstrap's network installs. patch is not
# pre-installed here because setup.sh installs it before the tmux build needs it.
RUN DEBIAN_FRONTEND=noninteractive apt-get update \
    && apt-get install -y --no-install-recommends sudo curl git make ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /root/dotfiles

# setup.sh drives the repo itself (make stow targets, tmux patches, the
# claudecode package), so the image needs the repo content, not just the
# script.
COPY Makefile ./
COPY bootstrap/ bootstrap/
COPY shell/ shell/
COPY tmux/ tmux/
COPY isort/ isort/
COPY agents/ agents/
COPY opencode/ opencode/
COPY claudecode/ claudecode/

# Run the base bootstrap; the green run leaves the completion stamp the
# AI stage's gate consumes. SKIP_CHSH=1: setup.sh skips chsh inside a
# container. Build exactly this stage with: docker build --target base.
RUN DEBIAN_FRONTEND=noninteractive SKIP_CHSH=1 ./bootstrap/setup.sh \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* \
    && git config --global --add safe.directory '*'

# Dotfiles are mounted at runtime via: docker run -v .:/root/<dir> (see make run)
ENV SHELL=/bin/zsh
CMD ["/bin/zsh"]

# The AI image is a second stage over the tagged base image, so the two
# share layers and the base bootstrap runs exactly once; this stage's
# only work is the AI phase, whose gate consumes the stamp the base
# stage's green run left, and it selects its tools explicitly through
# --tools so the image never rides the prompt default. Build it only
# through `make build-ai`, which builds and tags the base image first.
FROM base_dev:latest AS ai

RUN DEBIAN_FRONTEND=noninteractive SKIP_CHSH=1 ./bootstrap/setup.sh --ai --tools="opencode claude"
