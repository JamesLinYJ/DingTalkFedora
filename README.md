<p align="center">
  <img src="docs/package.svg" width="92" height="92" alt="本地打包：DEB 转 RPM">
</p>
<h1 align="center">钉钉 Fedora / RHEL 系一键安装器</h1>
<p align="center">从钉钉官网下载 Linux DEB，在本机生成客户端 RPM 和两个兼容包，再交给 DNF 安装。</p>
<p align="center">
  <a href="#一键安装">一键安装</a> ·
  <a href="#只构建不安装">只构建，不安装</a> ·
  <a href="#支持范围">支持范围</a> ·
  <a href="#更新和卸载">更新和卸载</a>
</p>

**非官方工具。** 本项目与钉钉科技有限公司及阿里巴巴集团无隶属、授权或背书关系。仓库不提供钉钉客户端或预编译 RPM。生成的 RPM 留在本机，不是厂商签发的软件包。

## 一键安装

准备好 Git 和 Bash，在使用 DNF 的 Fedora 或 RHEL 系发行版上以普通用户运行。**不要用 `sudo` 启动整个脚本**，安装器只在安装缺少的构建依赖和生成的 RPM 时调用 `sudo`。

```bash
git clone https://github.com/JamesLinYJ/DingTalkFedora.git dingtalk-fedora
cd dingtalk-fedora
./install.sh
```

安装器按本机架构查询[钉钉官方下载入口](https://www.dingtalk.com/download)，支持断点续传。安装后会检查软件包、桌面入口、兼容库、沙箱权限和 ELF 依赖。检查通过后，从桌面菜单或终端运行 `dingtalk`。要自动打开客户端，可在安装时加 `--launch`。

**已下载官方 DEB？** 可直接指定一个文件，适合固定版本。请将示例路径换成实际文件名：

```bash
./install.sh "$HOME/Downloads/dingtalk.deb"
```

指定本地文件只跳过客户端下载。缺少构建依赖或兼容库源码缓存时仍需联网。转换前，脚本会检查 `/var/tmp` 是否有约 **DEB 大小的 3 倍再加 512 MiB** 的可用空间。

## 只构建，不安装

```bash
./install.sh --build-only --no-deps --output ./dist
```

`--build-only` 跳过三个成品 RPM 的安装，但默认仍会补装构建依赖。加上 `--no-deps` 后，缺少依赖就列出清单并退出。此组合仍会按需联网下载文件。

| 默认输出到 `dist/` 的软件包 | 用途 |
| --- | --- |
| `com.alibabainc.dingtalk-*.rpm` | 转换后的客户端、桌面入口和启动包装器。另写入同名 `.sha256` 文件。 |
| `dingtalk-private-openldap24-*.rpm` | 为客户端自带的 `libcurl.so.4` 提供 `OPENLDAP_2.4_2` 符号版本。 |
| `dingtalk-private-pangox-*.rpm` | 提供客户端需要的 `libpangox-1.0.so.0`。 |

`--output DIR` 可更换输出目录，`--keep-work` 保留 DEB 转换临时目录。完整参数见 `./install.sh --help`。

## 支持范围

| 环境 | 支持情况 |
| --- | --- |
| Fedora · `x86_64` | 主要目标。项目此前记录了 Fedora 46 上的验证，使用 `amd64` DEB。 |
| `aarch64` | 已实现 `arm64` DEB 转换和兼容库原生构建，仍需更多真机验证。 |
| CentOS Stream、RHEL、Rocky Linux、AlmaLinux 9 / 10 | 尽力支持。部分构建依赖可能需要 CRB 或 CodeReady Builder。 |

转换器拒绝其他架构或与本机不匹配的 DEB。[启动包装器](packaging/files/dingtalk-wrapper)默认使用 Qt `xcb` 后端，Wayland 桌面通常需要 XWayland。

## 安装器做了什么

- **下载与缓存**：[下载脚本](scripts/download-dingtalk-deb.sh)按架构解析 HTTPS 入口，并检查最终地址是否属于 `dingtalk.com`。每次自动下载都会先查询版本，校验通过的同名缓存可直接复用。默认缓存位于 `~/.cache/dingtalk-fedora/`，其中 `downloads/` 保存 DEB 和续传文件，`sources/` 保存开源源码。
- **校验**：下载完成后检查 DEB 归档结构及压缩流，记录本地 SHA-256 供后续复核。它能帮助发现缓存变化，**不能代替厂商签名**。[兼容库构建脚本](scripts/build-compat.sh)则预先固定了 OpenLDAP 和 Pangox 源码的 SHA-256。
- **转换**：[转换器](scripts/build-dingtalk-rpm.sh)核对包名和架构，不执行 DEB 维护脚本。[解包器](scripts/safe-extract-tar.py)将客户端内容限制在 `opt/apps/com.alibabainc.dingtalk` 目录树，拒绝绝对路径、路径穿越、越界链接、设备文件和 FIFO。
- **兼容性**：打包时移除部分随附的旧 C++ 和图形运行库，不改写钉钉主程序。两个兼容包将库放到 `/usr/lib64/dingtalk-compat`，由 `/usr/bin/dingtalk` 为客户端进程加载，不替换系统 OpenLDAP 或 Pango。
- **安装与验证**：保留 `chrome-sandbox` 的 root 归属及 `4755` 模式。[安装后检查](scripts/verify-install.sh)可以单独重跑，但通过检查不代表登录和所有桌面功能已经验证。

**如果安装器提示有待处理的 DNF 离线更新**，请先完成系统更新再重试。已生成的 RPM 会留在输出目录。安装器不会覆盖系统的 RPM 签名策略或 DNF 的 `localpkg_gpgcheck` 设置。

## 隐私与网络访问

安装器不改变钉钉的登录、授权、更新或安全机制。安装脚本不需要钉钉账号，不读取聊天记录，也不向项目维护者上传安装包、校验值或日志。管理员密码只在系统的 `sudo` 提示中输入。自动下载会访问钉钉、OpenLDAP 和 GNOME 的分发站点，DNF 还会访问系统配置的软件源。客户端启动后的网络行为由钉钉自身决定。

## 更新和卸载

在项目目录重新运行 `./install.sh`，即可按官网当前提供的版本重新构建并交给 DNF 处理。卸载时先核对 DNF 列出的事务：

```bash
sudo dnf remove com.alibabainc.dingtalk \
  dingtalk-private-openldap24 dingtalk-private-pangox
```

卸载不会主动删除用户聊天缓存、配置、下载缓存或本地构建产物。

## 开发与测试

| 命令 | 检查范围 |
| --- | --- |
| `make test` | 使用[自制微型 DEB](tests/make-fixture-deb.sh)和模拟下载，检查缓存、转换、RPM 元数据、桌面入口和归档边界，不需要钉钉客户端。 |
| `make compat` | 获取或复用校验通过的开源源码，按 [RPM 规范和补丁](packaging)构建两个兼容包。 |

[Fedora 容器 CI](.github/workflows/ci.yml)运行转换测试并构建兼容包，不启动真实客户端。另见[测试脚本](tests/run.sh)、[贡献指南](CONTRIBUTING.md)和[安全问题报告方式](SECURITY.md)。

## 法律与许可

本项目原创脚本、测试和打包逻辑采用 [Apache License 2.0](LICENSE)。再发布时请保留许可证、[NOTICE](NOTICE) 和适用的归属声明，修改文件需标明变更。[中文许可说明](LICENSE.zh-CN)仅作参考，以英文原文为准。

Apache-2.0 不适用于钉钉客户端、商标、账号或在线服务。下载、转换和使用专有客户端须遵守厂商许可及服务条款。OpenLDAP、Pangox 和第三方补丁保留各自的许可证及来源声明。
