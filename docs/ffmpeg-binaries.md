# 内置 ffmpeg 二进制来源说明

XRead 的「m3u8 视频下载」功能由 Rust 后端调用同目录的 ffmpeg 完成（HLS 分片 → mp4，
并通过 `-progress` 解析真实进度）。打包工程在 `build.sh` / `scripts/build-wsl2-package.sh`
中会把 `backend/ffmpeg/ffmpeg-<arch>` 复制到产物的 `bin/` 目录，与后端二进制同目录，
后端通过 `current_exe().parent()` 定位。

> **为什么仓库里没有这两个二进制？**
> `ffmpeg-amd64`（166 MB）与 `ffmpeg-arm64`（99 MB）单个文件都超过 GitHub 的 100 MB
> 硬性上限，无法随本仓库分发；它们属于构建产物，也不应进 git 历史。
> 因此这里**只记录精确来源与校验方式**，出包前按本文获取并放置到
> `backend/ffmpeg/` 即可。缺文件时 `build.sh` 会打印警告并继续打包，
> 只是视频下载功能会降级为「依赖目标系统已安装的 ffmpeg」。

## 1. 来源（BtbN/FFmpeg-Builds）

两个二进制均取自开源项目 **[BtbN/FFmpeg-Builds](https://github.com/BtbN/FFmpeg-Builds)**
的 `latest` Release —— 这是 FFmpeg 官方代码的高频自动构建，GPL 授权，`--enable-gpl`。

| 文件 | 对应 Release 资产 | 内嵌版本 | 架构 |
| --- | --- | --- | --- |
| `ffmpeg-amd64` | `ffmpeg-master-latest-linux64-gpl.tar.xz` | `N-124111-g9e90fa505e-20260427`（2026-04-27 master 快照） | x86_64 |
| `ffmpeg-arm64` | `ffmpeg-master-latest-linuxarm64-gpl.tar.xz` | `n7.1.5-20260723`（2026-07-23 快照） | aarch64 / armv8-a |

- 直链（`/latest/` 固定指向最近一次成功构建，内容滚动更新）：

  ```
  https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-linux64-gpl.tar.xz
  https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-linuxarm64-gpl.tar.xz
  ```

- 关键编译配置（两个二进制一致）：`--prefix=/ffbuild/prefix`、`--enable-gpl
  --enable-version3`、`--enable-openssl`（**HTTPS / HLS 下载必需**）、
  `--enable-libx264 --enable-libx265`、编译器 `gcc 15.2.0 (crosstool-NG 1.28.0.23_185f348)`。
- 链接方式：动态链接（ELF `dynamically linked`，依赖 glibc / libgcc_s），
  要求目标系统具备 glibc 运行时；飞牛 fnOS 与 WSL2 均满足。

> 历史上曾尝试 [johnvansickle.com](https://johnvansickle.com/ffmpeg/) 的静态版
> （7.0.2-static），但其在本 environment 转码时触发 SIGSEGV，且 TLS 后端为 gnutls，
> 与部分 m3u8 源不兼容，已弃用。旧 arm64 备份保留为 `ffmpeg-arm64.gnutls.bak`，不参与打包。
> 最终统一采用上表的 BtbN / openssl 版。

## 2. 校验值（SHA-256）

获取后务必校验，确认与下表一致再放置：

```
ce081b99e8f2cd4d229bf89f2d12060032ea47ce7108c736b5e30542386b25c0  ffmpeg-amd64
9af3811f51382584f3d8c953bcfc79e9ff2b4102c656fd11130aeaacd21755be  ffmpeg-arm64
```

> 注意：`/latest/` 资产会滚动更新，**新下载的字节与上面版本不同是正常的**；
> 只要版本满足「BtbN GPL 构建 + `--enable-openssl`」即可用于打包，
> 更新校验值后同步本表即可。上面这组哈希对应当前归档的这两个具体文件。

## 3. 获取与放置

```bash
# 1) 下载（二选一：直链，或从资料库 xread-ffmpeg 目录取已归档副本）
curl -fL -o /tmp/ff-amd64.tar.xz \
  https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-linux64-gpl.tar.xz
curl -fL -o /tmp/ff-arm64.tar.xz \
  https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-linuxarm64-gpl.tar.xz

# 2) 解包，取出 bin/ffmpeg
mkdir -p /tmp/ff && tar -xf /tmp/ff-amd64.tar.xz -C /tmp/ff
FF64=$(find /tmp/ff -type f -path '*/bin/ffmpeg' | head -1)

# 3) 放到打包工程的 backend/ffmpeg/ 并校验
cp "$FF64" backend/ffmpeg/ffmpeg-amd64
sha256sum backend/ffmpeg/ffmpeg-amd64
# arm64 同理（在 arm64 主机上，或取已归档副本）
```

归档副本：这两个二进制已备份到 WorkBuddy 资料库的 `xread-ffmpeg` 目录，
可直接取用，避免重复下载（GitHub Release 在本环境下载很慢）。

## 4. 运行时校验

打包校验脚本 `tests/backend-freshness.sh`（T12）只校验后端二进制的路由覆盖，
不校验 ffmpeg。ffmpeg 的可用性在后端运行时自检：启动脚本/`status` 接口会检查同目录
`bin/ffmpeg-<arch>` 是否存在。出包后可抽查：

```bash
# amd64（本机可执行）
./backend/ffmpeg/ffmpeg-amd64 -version | head -1
./backend/ffmpeg/ffmpeg-amd64 -protocols 2>&1 | grep -iE 'https|tls'   # 必须含 https

# arm64（需 qemu-aarch64-static 或 arm64 主机）
qemu-aarch64-static -L /usr/aarch64-linux-gnu ./backend/ffmpeg/ffmpeg-arm64 -version 2>&1 | head -1
```

## 5. 参考

- BtbN/FFmpeg-Builds：<https://github.com/BtbN/FFmpeg-Builds>
- 版本/配置以二进制内嵌信息为准：`ffmpeg -version`（amd64）、
  `strings ffmpeg-arm64 | grep 'configuration:'`（arm64 无法本机执行时）。
- 打包集成位置：`build.sh`（`backend/ffmpeg/ffmpeg-$ARCH` → `app/bin/ffmpeg-$ARCH`）、
  `scripts/build-wsl2-package.sh`（→ WSL2 包 `bin/`）。
