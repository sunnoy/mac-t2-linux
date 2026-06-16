#!/bin/bash

set -eu -o pipefail

DOCKER_IMAGE=ubuntu:24.04

# 拉最新基础镜像; 拉不到(代理/Docker Hub 抽风)就用本地缓存, 不让 set -e 带崩构建
docker pull ${DOCKER_IMAGE} || echo ">>> docker pull 失败, 用本地缓存的 ${DOCKER_IMAGE}"
docker run \
  --privileged \
  --rm \
  -t \
  -v "$(pwd)":/repo \
  ${DOCKER_IMAGE} \
  /bin/bash -c 'cd /repo && ./build.sh'
