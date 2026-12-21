# QuantMac

QuantMac 是一款原生 macOS 量化策略研究应用，使用 SwiftUI 构建，不是 Electron 或网页套壳。它可以导入本地回测/成交报告，计算专业绩效表，拉取无需经纪商账户的公开行情，并把当前分析发给本机 Agent CLI。

本软件仅用于研究，不构成投资建议。

## 功能

- 导入 CSV、TSV、JSON、Excel `.xlsx` 报告
- 绩效表：累计收益、CAGR、波动率、Sharpe、Sortino、最大回撤、Calmar、胜率、Profit Factor
- 成交明细 Trade Blotter、持仓与敞口、21 期滚动收益/波动/夏普/回撤
- 美股与加密货币公开行情
- 本地 Agent CLI：发送数据摘要与分析表，显示命令输出
- GitHub Actions 在 macOS 上编译并产出 `.app` zip 与 dmg

## 系统要求

- macOS 14 或更高
- Xcode 15 或更高（本仓库在 Xcode 27 上验证）
- 可选： [XcodeGen](https://github.com/yonaskolb/XcodeGen)（仅在需要重新生成工程时）

## 构建

```bash
# 如工程文件缺失
xcodegen generate

xcodebuild \
  -project QuantMac.xcodeproj \
  -scheme QuantMac \
  -configuration Debug \
  -destination 'platform=macOS' \
  CODE_SIGN_IDENTITY='-' \
  CODE_SIGNING_REQUIRED=NO \
  build
```

或：

```bash
make build
make run
```

本地打包 zip 与 dmg：

```bash
make package
# 产物在 dist/QuantMac.app.zip 与 dist/QuantMac.dmg
```

无界面校验（导入示例数据、计算指标、请求行情）：

```bash
make verify
# 或
QuantMac.app/Contents/MacOS/QuantMac --headless-verify --sample-dir "$PWD/SampleData" --out /tmp/quantmac-verify.json
```

应用未启用 App Sandbox，以便读取用户选择的本地文件并启动本机 CLI。请只运行你信任的 Agent 命令。

## 导入格式

示例文件在 [`SampleData/`](SampleData/)：

| 文件 | 内容 |
| --- | --- |
| `strategy_report.json` | 含 `equity`、`trades`、`positions` 的完整报告 |
| `equity_curve.csv` | 日期 + 净值 |
| `trades.csv` | 成交明细 |
| `positions.csv` | 持仓 |
| `trades.xlsx` | 三个工作表：equity / trades / positions |

列名支持中英文别名，例如：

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

## 实时行情

默认使用**无需 API Key、无需经纪商账户**的公开接口：

| 资产 | 来源 | 延迟说明 |
| --- | --- | --- |
| 美股 | Yahoo Finance chart API `https://query1.finance.yahoo.com/v8/finance/chart/{symbol}` | 公开网页行情，通常延迟约 15 分钟，不是交易所直连。Yahoo 失败时回退到 Stooq CSV `https://stooq.com/q/l/`，同为延迟/日终报价。 |
| 加密货币 | CoinGecko `https://api.coingecko.com/api/v3/simple/price` | 聚合报价，通常延迟约 1 分钟。 |

这些接口可能变更、限流或中断，报价仅供研究对照。

可选：在应用 **设置** 中填写 Alpha Vantage API Key。密钥只写入本机 `UserDefaults`，不要提交到 Git。仓库不包含任何密钥。

## Agent CLI

应用不会假设某一种 CLI 已经安装，也不会内置密钥。

1. 打开 **Agent** 或 **设置**
2. 点击“检测 CLI”。会在 `PATH` 与常见目录中查找 `claude`、`codex`、`gemini`、`cursor-agent`、`agent`、`ollama`、`llm`、`aichat`、`sgpt`
3. 填写命令（名称或绝对路径）和可选参数
4. 点击“发送分析”

QuantMac 会把当前数据集摘要、绩效表、成交、持仓、滚动指标和行情写到该进程的标准输入，并显示标准输出/错误。

若未配置命令且检测不到常见 CLI，界面会明确报错，而不会静默失败。

`ollama` 在未填写参数时默认使用 `run llama3.2`，你需要本机已拉取对应模型。

## 如何发布 Release

本仓库的 GitHub Actions 工作流 [`.github/workflows/macos-build.yml`](.github/workflows/macos-build.yml) 会在 `macos-latest` 上：

1. 用 `xcodebuild` 编译 Release
2. 运行 `--headless-verify`
3. 生成 `QuantMac.app.zip` 与 `QuantMac.dmg`
4. 上传为 workflow artifact

它**不会**自动创建 GitHub Release 或 tag。

手动发布步骤：

```bash
# 1. 确认 main 上的 macOS Build 工作流已通过
# 2. 本地或 CI 下载 artifact，或自行打包
make package

# 3. 打 tag 并创建 GitHub Release（仅在你准备对外发布时）
git tag v1.0.0
git push origin v1.0.0
gh release create v1.0.0 dist/QuantMac.app.zip dist/QuantMac.dmg --title "QuantMac v1.0.0" --notes "Native macOS build"
```

下载后若 Gatekeeper 拦截未公证应用，可在“系统设置 → 隐私与安全性”中允许打开，或执行：

```bash
xattr -dr com.apple.quarantine QuantMac.app
```

## 项目结构

```
QuantMac/                 SwiftUI 应用源码
SampleData/               示例 CSV / JSON / XLSX
scripts/package_app.sh    本地与 CI 打包
scripts/generate_samples.py
.github/workflows/macos-build.yml
QuantMac.xcodeproj        Xcode 工程
```

## 许可与风险

行情来自第三方公开接口，可能延迟、缺失或变更。绩效指标依赖导入数据质量。Agent CLI 的输出由你本机安装的模型或工具产生。
