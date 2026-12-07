# 发布说明

## 准备源码和开发构建

```sh
scripts/test.sh
python3 scripts/test-local-routes.py
scripts/build.sh --universal
python3 scripts/package-release.py
```

`dist/exit-monitor-2.0.0-source.zip` 只包含明确列入清单的源码、示例、文档和工作流。旧版应用、构建缓存、个人配置和工作区备份不会进入源码包。应用压缩包只包含新构建的 `Exit Monitor.app`，不包含本机 Application Support 或偏好设置。

源码包解压后可以独立构建，不依赖当前工作区的历史版本文件。

## 签名与公证

当前脚本使用 ad-hoc 签名，适合本地开发和源代码分发。它不等价于 Developer ID 签名或 Apple 公证。

正式二进制分发需维护者用自己的 Developer ID、Hardened Runtime 和 Apple 公证流程处理，再重新压缩应用。不要将开发证书、密钥、Apple 凭据或公证配置放进仓库。这里没有自动提交到 Apple 的流程。

## GitHub

源码仓库：[ShaneW923/exit-monitor](https://github.com/ShaneW923/exit-monitor)。日常开发可以直接 clone 此仓库；源码压缩包是独立分发的副本。

仓库根目录应包含 Sources、Tests、Examples、scripts、docs、Package.swift、README、LICENSE、CONTRIBUTING 和 .github。不要把整个旧工作目录直接拖到 GitHub。

CI 只做纯逻辑回归与编译，不自动发布 Release，也不运行需要登录桌面的 UI 测试。每次推送后应核对对应提交的工作流结果，当前状态见仓库 Actions 页面。

确认许可、版本和签名策略后，再创建公开 Release 并附上相应构建。
