# 预取的 T2 内核 .deb

`chroot_build.sh` 装 T2 内核时**优先用本目录下的本地 `.deb`**，本地没有才回退 `apt`
从 GitHub releases 的 t2 repo 装。因为 `linux-image-7.0.9-1-t2-noble` **有 112MB**，
经代理在容器内 apt 直接下载常超时（GitHub 预签名 URL 5 分钟过期，apt 重试也下不完）。

`.deb` 不入 git（112MB 超 GitHub 100MB 单文件上限，已在 `.gitignore` 排除）。需要时自行预取：

```bash
cd files/t2-kernel
BASE="https://github.com/AdityaGarg8/t2-ubuntu-repo/releases/download/noble"
for f in \
  linux-t2_7.0.9-1-noble_amd64.deb \
  linux-headers-7.0.9-1-t2-noble_7.0.9-1_amd64.deb \
  linux-image-7.0.9-1-t2-noble_7.0.9-1_amd64.deb ; do
  curl -L -C - --retry 30 --retry-delay 3 --retry-all-errors \
       --speed-limit 8000 --speed-time 30 -o "$f" "$BASE/$f"
done
# 校验完整: dpkg-deb --info linux-image-*.deb
```

换内核版本：同步改 `build.sh` 顶部 `KERNEL_VERSION`/`PKGREL`、本目录 `.deb` 文件名、以及上面的 URL。
预取目录为空也能 build（走 apt 回退），只是慢且依赖代理稳定。
