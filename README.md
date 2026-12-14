# 澜GitHub

给 iPhone 用的 GitHub 客户端。界面是简体中文，安装包是未签名 IPA，用你自己的证书或签名工具装到手机上。

可执行文件名是 `GitHubMobile`（纯 ASCII）。主屏幕上显示的名字是 **澜GitHub**。版本 **1.4.0**（构建号 9）。Bundle ID：`app.lan.githubmobile`。系统要求 iOS 17。界面采用清爽的中性色设计，支持跟随系统 / 浅色 / 深色，不再堆叠装饰性玻璃卡片。未签名 IPA 使用仓库脚本打包。

## 能做什么

- 底栏是「仓库」「搜索」「通知」「设置」。不登录可以在「搜索」里找公开仓库和用户。代码搜索需要令牌。
- 账号：设置里支持粘贴 / 更新个人访问令牌、可选的 GitHub OAuth 设备码登录，或在应用内打开 GitHub 网页（含邮箱登录）。网页登录只作用于网页端，不会变成原生 API 令牌。
- 外观：跟随系统、浅色、深色三种模式。统一的留白、字体、圆角和按钮层级，主界面只保留必要信息。
- 线路可以选官方直连、国内镜像，或你自己的 SSH 服务器。选了「我的 SSH」且保存过服务器时，打开应用会自动连接；手动断开后这一次前台不会马上再连。
- SSH 主机指纹首次连接时自动保存，之后指纹变化会拒绝连接，避免中间人攻击；可在 SSH 设置里查看或清除已保存的指纹。
- 仓库：我的仓库、星标、搜索、新建、改简介、星标、派生。
- 分支、提交记录、README。
- 议题：列表（支持加载更多）、新建、评论、关闭和重新打开。
- 合并请求：列表（支持加载更多）、查看、评论、新建、行内评论、提交审查（批准 / 请求修改 / 评论），以及合并方式选择（合并提交 / 压缩合并 / 变基合并）。
- 代码：按目录浏览，带行号的浅色语法着色，编辑或新建一个文件，通过官方 Contents API 提交到当前分支或新建分支；多文件草稿会保存在本机。
- Markdown：原生渲染标题、段落、引用、列表、任务列表、分割线和围栏代码块。
- 通知：列表、未读标记、左滑标记已读、全部已读。
- 线路：官方 GitHub 优先。失败或超时就按你排的顺序试下一条，并记住刚才成功的那条。官方 API 和公开文件的失败分开记，所以 raw 被墙时，登录仍然先试官方。触发 GitHub 限流时会显示可读的等待时间。

## 令牌和镜像

登录、私有仓库、改文件、议题和合并请求默认只请求 `api.github.com`，`Authorization` 不会发给第三方。

公开文件、头像和克隆地址可以走前缀镜像，请求里不带令牌。克隆地址也不会把令牌拼进 URL。

每条第三方镜像都有「允许把令牌发给这个镜像」。默认关闭。打开前会再确认一次：对方能看见令牌，也能用它操作你的 GitHub。只在你亲自运营或完全信任时打开。

重定向也不会把令牌带到另一个域名。官方地址之间的跳转可以保留令牌；从镜像跳到别处时会拿掉 `Authorization`。

没有令牌时不能：列出我的仓库和星标、打开私有仓库、新建仓库、改简介、星标、派生、提交或删除文件、发议题和合并请求、读取或标记通知。这些操作会直接说明需要令牌。

如果你已经有令牌：Classic 勾选 `repo` 和 `read:user`。细粒度给 Contents、Issues、Pull requests、Metadata；要新建仓库再加 Administration。星标接口对细粒度令牌不一定开放。

## 默认镜像，以及这次实际测了什么

默认列表可以增删、排序、停用和测试。测试只请求公开文件和 `https://api.github.com/zen`，不发送令牌。

2026-12-09 在这台构建机器（不是中国大陆网络）上，对 `github/gitignore` 的 `Swift.gitignore` 做了核对：

| 前缀 | 公开 raw | 公开 API `/zen` |
| --- | --- | --- |
| 官方 | 200，内容正确 | 主机有响应。这次无令牌请求得到 403 rate limit，不能说明登录会失败 |
| `https://gh-proxy.com` | 200，内容正确 | 200，返回了 zen 原文 |
| `https://ghfast.top` | 200，内容正确 | 403 |
| `https://gh.nxnow.top` | 200，内容正确 | 403 |
| `https://gh.qninq.cn` | 200，内容正确，比前几个慢 | 403 |

同日一份上海每日检测页写道：当天上海直连 `github.com` 和 `raw.githubusercontent.com` 打不开，`api.github.com` 可以打开，并把 `gh.qninq.cn` 写进可用示例。这里没有在大陆网络复测，所以不把「国内可用」写成事实。

下面这些在同一次探测里没有返回预期文件，所以没有放进默认列表：`ghproxy.net`（TLS 超时）、`mirror.ghproxy.com`（DNS 失败）、`ghproxy.com`（打开的是首页）、`ghproxy.link`（200 但是发布页 HTML）、`ghproxy.cfd`（跳到无关站点）。

jsDelivr 能取到同一个 gitignore，但它不是「原 URL 前面加前缀」，所以没有塞进这条线路列表。

## 还没有的功能

- 不是完整 Git：没有本地克隆和冲突合并。多个文件可以合成一次提交，单文件大约限制在 700KB。
- OAuth 设备码登录需要先在 GitHub 注册 OAuth App（勾选 Enable Device Flow），再把 Client ID 填到 `Info.plist` 的 `GitHubOAuthClientID`。未填写时只显示个人访问令牌登录。
- 代码搜索按 GitHub 的规定必须带令牌。
- Projects v2 没有对等的 REST 列表；这里只读经典 Projects，接口关闭时会说明，不编造。
- 语法颜色是按行的轻量着色，不是语言服务。
- 只做了 iPhone 尺寸，没有单独的 iPad 布局。

## 安装未签名 IPA

仓库里的工作流会在 `macos-15` 上打未签名 IPA。arm64 托管 runner 如果排队后被取消，同一工作流会再在 `macos-15-intel` 上打一次。手机上的二进制仍然是 iOS arm64，和主机是不是 Intel 无关。

产物是 Actions artifact：`GitHubMobile-unsigned-ipa`。自己在 Mac 上也可以：

```bash
bash scripts/package-unsigned-ipa.sh
```

输出在 `build/GitHubMobile-unsigned.ipa`。用 Sideloadly、轻松签、Feather 或 TrollStore 配上你自己的签名再安装。不要把令牌发给代签的人。

## OAuth 设备码登录

1. 在 GitHub 的 Settings → Developer settings → OAuth Apps 新建一个 OAuth App。
2. 勾选 **Enable Device Flow**。
3. 把它的 Client ID 填到 `GitHubMobile/Info.plist` 的 `GitHubOAuthClientID`。
4. 在应用设置里点「使用 GitHub 账号登录」，按提示在 GitHub 验证页输入一次性代码。

设备码流程不需要把 Client Secret 放进应用。令牌只会发送到 `github.com` 和 `api.github.com`。

## 测试

路由、令牌是否附带、重定向和 JSON 解码在 `LanCore` 里，不依赖 iOS：

```bash
swift test --package-path LanCore
```
