# QuantMac

在 Mac 上用同一笔虚拟本金比较不同交易规则。先看账户能涨到多少，再把鼠标移到曲线的低点，检查当时亏了多少、何时回本、规则是否有机会按预想价格成交。

原生 SwiftUI 应用，支持 macOS 14 及以上。研究和模拟只在本地计算，不连接券商，不执行真实交易。使用应用无需 Python、模型或付费行情账号。

[第一次使用](Research/Guide.md) · [八章课程与笔记](Research/Study.md) · [Notion、订阅和自动模拟](Research/Connections.md) · [实验规则与数据来源](Research/Protocol.md) · [导入示例](SampleData/)

## 从一次实验开始

1. 打开「策略对比」。如果没有历史行情，点「更新日线」或按 ⌘R，等候六组日线通过校验。已下载的历史可以离线使用。
2. 选 SPY、2011–2025、200 日均线和 0.05% 单边成本。三条线分别对应一次投入、每月分批和自己选择的规则。点「读懂结果」核对回撤与回本涨幅。点「成交明细」查信号日与实际模拟成交日。
3. 切换到 2008–2009，再去「实验验证」检查不同区间、成本和均线长度。选「导出」保存研究报告、逐日资产和订单。
4. 在「模拟账户」中选「历史演练」，从 2020 年开始，逐日走过 2 月 27 日和 28 日。观察收盘触发暂停与下一开盘清仓之间的差额。演练不会改动前瞻模拟账户。

## 从学习到复盘

- 「学习路线」内置原 Knowledge 的 8 章、51 节、32 道题，以及术语、代码示例和来源。实验覆盖成本、均线、分红、策略、未来数据、回撤、开盘跳空与过拟合。分组动量另用 470 只股票的旧课周线样本，与前瞻模拟隔离。
- 「研究笔记」可以摘录课程、保留实验条件与结果、重做实验、归档和批量导出。支持旧站备份和 Markdown 文件。
- 「Notion」支持通过个人连接预览页面、导入本机副本、按选择新建子页。需要单独授权。默认不连接、不上传，令牌可以只用于本次会话。
- 「模拟账户」可选收盘后自动检查完整日线，默认关闭。此功能需要窗口保持运行、Mac 唤醒并联网。只自动结算虚拟账户。

## 数据与实验范围

- 历史日线覆盖 SPY、QQQ、GLD、AAPL、MSFT 和 NVDA。数据来自 [Yahoo Finance](https://finance.yahoo.com/quote/SPY/history/)。行情图使用拆股调整价，回测用[含分红复权价](https://help.yahoo.com/kb/SLN28256.html)，开盘复权因子按当日收盘比例近似。
- 每个策略各有 10,000 美元期初现金。2011–2025 的每月分批把本金分成 180 份，无后续入金。现金不计息，可买碎股。默认每次成交扣 0.05%。信号形成后最早在下一交易日开盘成交。期末按收盘估值。
- 除持有和分批外，可比较 200 日均线、10 个月均线、12 个月动量、均值回归和在线逻辑回归。主区间分成开发、验证和回顾性测试三段，另有危机时期与 2026 年以来的观察。两种策略在危机期缺少预热数据。完整样本下共 240 组结果。
- 前瞻模拟使用独立的 100,000 美元账户和固定 200 日均线。新建仓位目标 12%，开盘调仓后单标的上限 15%，总仓位上限 75%。日亏损达到 3% 或从前高回撤达到 10% 时触发暂停。价格跳空会使实际模拟亏损超过阈值。只有更新日线时才结算新交易日，没有后台交易进程。
- 「收盘研究」在本地生成简报。财报摘要有固定日期。手动获取的新闻和美国国债收益率仅供对照，不参与历史信号。自选列表的公开报价与实验日线独立，来源包括 Yahoo、Stooq 和 CoinGecko。可选的 Alpha Vantage 密钥保存在本机 UserDefaults 中。
- 存续至今的六个标的存在幸存者偏差。模拟未覆盖税金、汇率、实际订单排队或市场冲击。历史结果不能预测未来收益。

## 安装与构建

仅使用 Apple Command Line Tools 即可在本机编译。使用近期 Swift 编译器和 macOS SDK，部署目标为 macOS 14。

```sh
make local
open dist/QuantMac.app
```

本地构建还会生成 `dist/QuantMac.app.zip`。如果项目位于同步目录，建议将 ZIP 解压到个人「应用程序」文件夹运行。签名仅用于本机校验，未做 Apple 公证。

| 命令 | 用途 |
|---|---|
| `make test` | 使用离线测试数据验证策略、账本、导入和命令调用 |
| `make research` | 首次下载日线到 Resources/market.sqlite，生成 Reports 下的报告，用 Python 3.9+ 标准库独立复算。已有快照时复用该文件 |
| `bash scripts/test.sh Resources/market.sqlite` | 加入真实行情快照的检查 |
| `make previews` | 读取该快照，在已登录的 Mac 图形会话中将界面预览写到 .build/previews |
| `make package` | 生成 dist/QuantMac.app.zip 与 dist/QuantMac.dmg |
| `make build`、`make run`、`make verify` | 使用完整 Xcode 编译、启动、无界面核验样本导入和公开报价 |

`make local` 在存在本地行情快照时把它放入应用，仅供个人研究。仅安装命令行工具时，打包沿用这个流程。完整 Xcode 和 [GitHub Actions](.github/workflows/macos-build.yml) 使用已提交的工程文件，产物包含教学周线，不含研究日线快照。自动构建只上传 ZIP 和 DMG 到该次运行。只有重建工程时才需要 XcodeGen 和 `make generate`。

应用更新后的行情与模拟账户保存在 `~/Library/Application Support/QuantMac/Lab/`，与命令行实验快照分开。首次运行和更新规则见[使用指南](Research/Guide.md)。公开数据可能被修订、限流或中断。2026–2028 年校验使用 [NYSE 公布的交易日历](https://www.nyse.com/markets/hours-calendars)，之后需维护日历。

## 导入格式

示例文件见 [`SampleData/`](SampleData/)。

| 文件 | 内容 |
| --- | --- |
| `strategy_report.json` | 含 `equity`、`trades`、`positions` 的完整报告 |
| `equity_curve.csv` | 日期 + 净值 |
| `trades.csv` | 成交明细 |
| `positions.csv` | 持仓 |
| `trades.xlsx` | 三个工作表：equity / trades / positions |

列名支持中英文别名。

- 日期：`date`, `datetime`, `日期`
- 净值：`equity`, `nav`, `净值`, `close`
- 成交：`symbol`/`代码`, `side`/`方向`, `quantity`/`数量`, `price`/`价格`, `pnl`/`盈亏`
- 持仓：`symbol`, `quantity`, `avgCost`/`成本`, `marketValue`/`市值`

JSON 可以是对象数组，或：

```json
{
  "equity": [{ "date": "2024-01-02", "equity": 1000000 }],
  "trades": [{ "date": "2024-01-03", "symbol": "AAPL", "side": "BUY", "quantity": 10, "price": 185.2, "pnl": 12.5 }],
  "positions": [{ "symbol": "AAPL", "quantity": 10, "marketValue": 1900 }]
}
```

若只有带盈亏的成交、没有净值序列，应用会从 100 的初始净值按日累计盈亏重建权益曲线。若没有持仓表，会按成交数量轧差得到净持仓。

旧版 `.xls` 不支持，请另存为 `.xlsx`、CSV 或 JSON。

## 可选的本地命令行工具

在「Agent」页点「检测 CLI」，选择可信的可执行文件及其参数。点「填入回测」可预览研究简报和实验表。编辑并核对文本后，点「发送分析」才将预览内容传给进程的标准输入。外部服务可能收到这些内容并计费。应用未启用 App Sandbox，请勿使用来源不明的命令或在文本中包含密钥、个人账户和隐私信息。

当参数为空时，`codex` 会先核对 ChatGPT 登录，仅在检查通过后启动只读的临时 `exec` 会话，`ollama` 使用 `run llama3.2`。模型由外部工具配置。默认超时 600 秒，没有自动启用特定模型、持续推理或无人值守任务。分析结果仅供阅读，不会自动改变策略、持仓或模拟账户。
