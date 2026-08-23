# 钉钉 Fedora / RHEL 系一键安装器

从钉钉官网获取当前 CPU 架构的最新 Linux `.deb`，**在本机安全转换成 RPM，并自动安装到 Fedora / RHEL 系发行版**。

本项目不包含、不缓存、也不发布钉钉安装包或任何钉钉专有二进制。生成的 RPM 只留在你的电脑上。

> 非钉钉官方项目，与钉钉科技有限公司或阿里巴巴集团无隶属关系。

## 为什么需要这个项目

钉钉官方目前只提供适用于统信 UOS、麒麟等系统的 DEB 安装包。直接使用 `alien` 转换后，在 Fedora 上通常还会遇到：

- `libpangox-1.0.so.0` 已从现代 Pango 中移除；
- 钉钉自带 `libcurl.so.4` 需要 Debian 的 `OPENLDAP_2.4_2` 符号版本；
- DEB 维护脚本会遍历 `/home`、复制桌面图标和删除运行库，不适合原样放进 RPM；
- 钉钉附带的旧 `libstdc++`、GBM 和 GL 库可能覆盖 Fedora 新版系统库。

本项目会从开源源代码构建两个**仅供钉钉使用的私有兼容包**，安装到 `/usr/lib64/dingtalk-compat`，不会替换系统 OpenLDAP 或 Pango。

## 项目边界

- 不包含、镜像或发布钉钉客户端及其专有代码；
- 不修改钉钉可执行文件，不绕过账号登录、授权许可、更新或安全机制；
- 不执行 DEB 维护脚本，不读取钉钉账号、聊天记录或用户目录；
- 只转换软件包格式，并对独立的 OpenLDAP、Pangox 开源组件构建隔离兼容库；
- 所有下载均来自钉钉、OpenLDAP 或 GNOME 的 HTTPS 官方地址。

## 一键安装

```bash
git clone <本仓库的 Git 地址> dingtalk-fedora
cd dingtalk-fedora
./install.sh
```

不需要预先寻找下载链接。安装器每次都会解析[钉钉官方下载入口](https://www.dingtalk.com/download)，按本机架构选择官方 `amd64` 或 `arm64` DEB，下载完成后再转换、安装并验收。下载支持断点续传，并缓存到：

```bash
~/.cache/dingtalk-fedora/downloads/
```

官网仍是最新版且本地文件通过 SHA-256 复核时会直接复用，不会重复下载约 400 MiB 的安装包。

也可以显式传入已下载的官方 DEB，用于离线转换或固定版本：

```bash
./install.sh ~/Downloads/com.alibabainc.dingtalk_*.deb
```

安装器只在需要安装依赖和 RPM 时调用 `sudo`。不要使用 `sudo ./install.sh`。

## 常用选项

```text
--build-only       只生成 RPM，不安装
--launch           安装验证通过后启动钉钉
--keep-work        保留 DEB 转换的临时目录，便于调试
--no-deps          不自动安装缺少的构建依赖
--output DIR       指定 RPM 输出目录
```

例如只生成 RPM：

```bash
./install.sh --build-only --output ./dist
```

输出包括：

- `com.alibabainc.dingtalk-*.rpm`：从自动下载或显式提供的官方 DEB 本地生成；
- `dingtalk-private-openldap24-*.rpm`：私有 OpenLDAP 2.4 ABI；
- `dingtalk-private-pangox-*.rpm`：私有 Pangox 运行库。

## 安全设计

- 校验 DEB 包名和 CPU 架构；
- 只接受钉钉官网架构入口，并拒绝跳转到 `dingtalk.com` 域名以外的地址；
- 官方 DEB 使用 `.part` 文件断点续传，完成后检查 Debian 归档结构并记录本地 SHA-256；
- 流式、安全地解包 tar，拒绝绝对路径、`..` 穿越、越界链接、设备文件和 FIFO；
- 只允许 DEB 写入 `opt/apps/com.alibabainc.dingtalk`；
- 不执行 DEB 中的 `preinst`、`postinst`、`prerm` 或 `postrm`；
- 使用 SHA-256 固定 Pangox 和 OpenLDAP 开源源码；
- 兼容库放在私有目录，由 `/usr/bin/dingtalk` 启动包装器按进程注入；
- 安装后检查 RPM、`OPENLDAP_2.4_2`、Pangox、桌面入口、Chromium sandbox 权限和 ELF 依赖；
- 不覆盖系统的 RPM 签名或 DNF `localpkg_gpgcheck` 策略；
- 检测到 DNF 离线更新队列时停止安装并保留生成的 RPM，避免在线事务清除系统更新队列。

钉钉上游要求 `plugins/dtwebview/chrome-sandbox` 使用 root 所有、`4755` 权限。安装器会检查并保留这一模式。

## 隐私与网络访问

本项目不含遥测、统计或远程日志功能，也不需要钉钉账号凭据。`sudo` 密码只由操作系统自己的提示框读取，脚本不会接触或保存密码。

网络访问仅用于解析并下载官方钉钉 DEB，以及按固定 SHA-256 下载 OpenLDAP、Pangox 开源源码。DEB、生成的 RPM、校验值、日志及用户数据都不会上传到本项目维护者或其他第三方服务。

## 更新和卸载

钉钉发布新版本后，重新运行 `./install.sh` 即可自动获取官网最新版并升级。

卸载：

```bash
sudo dnf remove com.alibabainc.dingtalk \
  dingtalk-private-openldap24 dingtalk-private-pangox
```

用户数据不在 RPM 包内，卸载不会主动删除个人聊天缓存和配置。

## 支持范围

- Fedora：主要目标，Fedora 46 x86_64 已验证；
- CentOS Stream、RHEL、Rocky Linux、AlmaLinux 9/10：尽力支持，可能需要先启用 CRB/CodeReady Builder；
- x86_64：已验证；
- aarch64：转换和原生兼容库构建已实现，但需要更多真实设备测试；
- 其他 DEB 架构：当前拒绝安装，避免误装错误二进制。

钉钉上游启动器固定使用 Qt `xcb` 后端，因此在 Wayland 桌面中通常通过 XWayland 运行。

## 开发与测试

```bash
make test
make compat
```

测试使用项目自己生成的、无钉钉代码的微型 DEB fixture，模拟官网下载与缓存，并覆盖转换、RPM 元数据、桌面入口和恶意 tar 路径/链接拒绝逻辑。CI 还会从固定哈希的官方开源源码完整构建兼容 RPM。

项目目录：

```text
install.sh                         一键入口
scripts/download-dingtalk-deb.sh  官网最新版解析、缓存和断点续传
scripts/build-dingtalk-rpm.sh      DEB → RPM 安全转换器
scripts/build-compat.sh            私有兼容库构建器
scripts/verify-install.sh          安装后验收
scripts/safe-extract-tar.py        防路径穿越解包器
packaging/                         RPM spec、补丁和启动包装器
tests/                             无专有数据的端到端测试
```

## 法律与许可

本项目原创脚本和打包逻辑采用宽松的 [Apache License 2.0](LICENSE)，允许个人和商业使用、修改及再发布；再发布时需保留许可证、NOTICE 和相关归属声明。可先阅读[中文许可说明](LICENSE.zh-CN)，法律解释以英文许可证原文为准。

Apache-2.0 **只适用于本项目原创代码**，不适用于钉钉客户端，也不会授予钉钉商标、专有二进制或服务的任何权利。钉钉客户端仍由上游许可约束；下载、转换和使用时应遵守其许可与服务条款。OpenLDAP、Pangox 及第三方补丁保留各自许可证，详见 [NOTICE](NOTICE)。
