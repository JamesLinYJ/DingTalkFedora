# DingTalk Fedora Installer

[![CI](https://github.com/JamesLinYJ/dingtalk-fedora/actions/workflows/ci.yml/badge.svg)](https://github.com/JamesLinYJ/dingtalk-fedora/actions/workflows/ci.yml)

把钉钉官方 Linux `.deb` **在本机安全转换成 RPM，并自动安装到 Fedora / RHEL 系发行版**。

本项目不包含、不缓存、也不发布钉钉安装包或任何钉钉专有二进制。生成的 RPM 只留在你的电脑上。

> 非钉钉官方项目，与钉钉科技有限公司或阿里巴巴集团无隶属关系。

## 为什么需要这个项目

钉钉官方目前只提供适用于统信 UOS、麒麟等系统的 DEB 安装包。直接使用 `alien` 转换后，在 Fedora 上通常还会遇到：

- `libpangox-1.0.so.0` 已从现代 Pango 中移除；
- 钉钉自带 `libcurl.so.4` 需要 Debian 的 `OPENLDAP_2.4_2` 符号版本；
- DEB 维护脚本会遍历 `/home`、复制桌面图标和删除运行库，不适合原样放进 RPM；
- 钉钉附带的旧 `libstdc++`、GBM 和 GL 库可能覆盖 Fedora 新版系统库。

本项目会从开源源代码构建两个**仅供钉钉使用的私有兼容包**，安装到 `/usr/lib64/dingtalk-compat`，不会替换系统 OpenLDAP 或 Pango。

## 快速使用

### 1. 下载官方 DEB

从[钉钉官方下载页](https://www.dingtalk.com/download)下载与电脑架构一致的 Linux DEB。目前已验证 `amd64` / `x86_64`；`arm64` 构建路径为实验性支持。

### 2. 一键安装

```bash
git clone https://github.com/JamesLinYJ/dingtalk-fedora.git
cd dingtalk-fedora
./install.sh ~/Downloads/com.alibabainc.dingtalk_*.deb
```

如果 DEB 位于 `~/Downloads` 且文件名包含 `dingtalk`，可以省略路径：

```bash
./install.sh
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
./install.sh --build-only --output ./dist ~/Downloads/dingtalk.deb
```

输出包括：

- `com.alibabainc.dingtalk-*.rpm`：从你提供的官方 DEB 本地生成；
- `dingtalk-private-openldap24-*.rpm`：私有 OpenLDAP 2.4 ABI；
- `dingtalk-private-pangox-*.rpm`：私有 Pangox 运行库。

## 安全设计

- 校验 DEB 包名和 CPU 架构；
- 流式、安全地解包 tar，拒绝绝对路径、`..` 穿越、越界链接、设备文件和 FIFO；
- 只允许 DEB 写入 `opt/apps/com.alibabainc.dingtalk`；
- 不执行 DEB 中的 `preinst`、`postinst`、`prerm` 或 `postrm`；
- 使用 SHA-256 固定 Pangox 和 OpenLDAP 开源源码；
- 兼容库放在私有目录，由 `/usr/bin/dingtalk` 启动包装器按进程注入；
- 安装后检查 RPM、`OPENLDAP_2.4_2`、Pangox、桌面入口、Chromium sandbox 权限和 ELF 依赖；
- 检测到 DNF 离线更新队列时，不会让在线 DNF 事务清除它。依赖已齐全时改用经过 `rpm --test` 验证的本地原子事务。

钉钉上游要求 `plugins/dtwebview/chrome-sandbox` 使用 root 所有、`4755` 权限。安装器会检查并保留这一模式。

## 更新和卸载

下载新的官方 DEB 后重新运行同一命令即可升级。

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

测试使用项目自己生成的、无钉钉代码的微型 DEB fixture，覆盖转换、RPM 元数据、桌面入口和恶意 tar 路径拒绝逻辑。CI 还会从固定哈希的官方开源源码完整构建兼容 RPM。

项目目录：

```text
install.sh                         一键入口
scripts/build-dingtalk-rpm.sh      DEB → RPM 安全转换器
scripts/build-compat.sh            私有兼容库构建器
scripts/verify-install.sh          安装后验收
scripts/safe-extract-tar.py        防路径穿越解包器
packaging/                         RPM spec、补丁和启动包装器
tests/                             无专有数据的端到端测试
```

## 法律与许可

项目脚本使用 MIT License。第三方源码和补丁保留各自许可，详见 [NOTICE](NOTICE)。钉钉客户端是上游专有软件；下载、转换和使用它时请遵守钉钉的许可与服务条款。
