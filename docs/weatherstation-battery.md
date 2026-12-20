# 三台锂电池天气站设计（共用载板）

> 状态：**工作间载板已焊接；工作间/客厅固件已实现并编译通过（2026-11-25）**，主卧固件待写。  
> 2026-11-07 按“三台机队 + 一块共用载板 + 主卧集成 PMS5003”重写；旧的单机方案在 git 历史里。  
> 现有 `weatherstation_*.yaml`（NodeMCU + MQTT/Domoticz）保持原样，等新板验证完成后再退役。  
> PCB 已打板；固件按 §8 落地，工作间配置见 `weatherstation_gongzuojian_battery.yaml`。

---

## 1. 机队与目标

| 位置 | 设备名（沿用旧设备） | 传感器 | 电池 | 气候间隔 | PMS 间隔 | 载板装配 |
|---|---|---|---|---|---|---|
| 客厅 | `weatherstation-livingroom` | BME280（0x76）+ PMS5003 | 1×18650 | 5 min | 60 min，23:00–07:00 停 | U5 + P3 |
| 主卧 | `weatherstation-zhuwo` | AHT20（0x38）+ BMP280（0x76）+ PMS5003 | 1×18650 | 10 min | 60 min，23:00–07:00 停 | U4/U5 + P3 |
| 书房 | `weatherstation-gongzuojian` | AHT20 + BMP280 | 1×18650 | 15 min | — | U4/U5 |

决策（2026-11-07）：

- 数据后端统一走 **HA 原生 API**，不再用 MQTT/Domoticz；
- 主卧/书房买 **AHT20 单模块**，现有两只 BMP280 继续用；客厅继续用 BME280；
- 主卧 PMS 每 **60 min** 采样，夜间 23:00–07:00 停；气候每 **10 min**；书房每 **15 min**（与客厅同容量，间隔放宽省电）；
- 充电电流统一 **1 A**（RPROG 1.2k，三台一致，单节 3000 mAh 约 0.33C）；
- 三台共用 **一块全功能载板**；**2026-11-25 起客厅也装 PMS5003**（P3 装满，60 min、夜间停），只有书房空贴 PMS 段；
- 三台共用 **一种外壳**，按 1×18650 + PMS 尺寸设计；客厅/主卧 PMS 外挂，书房背板出线口封住。

决策（2026-11-13，BL0906 项目已完成，工作集中到天气站）：

- **取消 14500**，三台统一 1×18650；充电电流三台统一 1 A，RPROG 全用 1.2k，不需要按节点改模块电阻；
- 书房间隔仍 15 min，但理由从「容量未知」改为「省电、留续航余量」；
- TP4056 模块的**焊盘布局待定**：现有 HW-373 模块 6 个焊盘不在一条线上（OUT-/B-/B+/OUT+ 在长边，IN+/IN- 在 Type-C 两侧），且 8205A 是低边保护、`B+`/`OUT+` 直连属正常；最终二选一——买单排 6 焊盘模块（保留排针方案），或按实测坐标直贴（见 7.1.1 U2）。

决策（2026-11-14，外壳与载板定稿）：

- **取消主卧双节并联**：三台统一 1×18650，删除 J4/F2；电池座按实测 **78 × 22 × 21 mm**（带簧片单节座）做仓，点胶固定、无检修盖；
- **PMS5003 改为盒外挂件**：载板仍留 P3（升压 + 8P 座，客厅/书房空贴），PMS 不装在盒内，背板留 **22 × 12 mm** 排线出线口（8P 2.54 母头胶壳约 20.3 mm 宽，12×10 穿不过）；
- **外壳定稿**：打印件 bbox **94.8 × 77.8 × 50.39 mm**（base；立放约 94.8 宽 × 77.8 高含脚），盖板朝前、9 条竖向通风槽、2 个 Φ3 导光孔、左壁 USB-C 凹槽、底面 6 个 Φ4 进气孔、4 个圆角支撑脚（着地 10×12、高 5，四边往上收到 6×8，打印不外悬）；PLA 两件 ≈101.3 g（base 69.3 + lid 32.0）；
- **载板定稿并布线完成**：48 个器件 + 3 个 Mark 点，`pcb drc` passed、`pcb check` ERROR=0，详见 10.2；
- 工程快照与源文件随代码提交（`hardware/室内天气站/`、`.easyeda/snapshots/`）。

改造目标：

- 单节 1×18650，USB-C 充电（不再做双节并联）；
- **边充边用**，USB 插入时保持在线，方便 HA 和 OTA；
- 电池模式深度睡眠，按上表间隔唤醒采样；
- AHT20 替换 DHT11；DHT11 原来占用的 D3/GPIO0 释放；
- 主卧 PMS5003 集成在同一节点，5 V 升压 + 硬开关，睡着时彻底断电；
- 全部用现成模块 + 一块载板，模块经排针/端子接入，ESP-12F 裸模块直接贴焊；
- 裸电芯必须外加保护：TP4056+DW01A 保护板 + 每节 PTC。

关键约束：

- ESP8266 持续开 WiFi 约 70–80 mA，必须深度睡眠。按每次唤醒 6–10 s、平均 80 mA、深睡 35–50 µA 估算。
- 载板用**裸 ESP-12F 模块**（无板载 LDO/串口芯片），3V3 由 HT7833 提供；深睡电流天然是芯片级的。
- ESP8266 定时深睡必须把 **GPIO16 经 470 Ω 接到 RST**。
- ESP8266 ADC 固定 0–1 V，ESPHome 的 `attenuation` 只支持 ESP32，ESP8266 配置里不能写。
- AHT20 首读约 80 ms；BMP280 16x 温压约 76 ms；BME280 三通道约 113 ms。唤醒后必须显式 `component.update`。
- PMS5003 是 5 V 器件，工作电流 ≤100 mA；上电后约 30 s 数据才稳定（ESPHome `STABILISING_MS = 30000`）。
- PMS 不能直接照搬 ESPHome 的被动/睡眠模式：深睡唤醒后计时从 0 开始，等不到测量。必须 `update_interval: 0s`（主动连续）+ 硬件控制 5 V 通断。
- 单节 18650，无需并联/均衡；TP4056 模块自带 DW01A+8205A 保护，电芯与模块之间另串 PTC。
- 三台统一 **3.7 V 锂离子 18650**（满 4.2 V），不能用 LiFePO4。

---

## 2. 总体方案

### 2.1 电源与负载共享

```
USB-C 5V ── TP4056 充电/保护模块 ── 18650 裸电芯（每节经 PTC）
                 │
                 ├── SS34 ── Vsys ── HT7833 ── 3V3 ── ESP-12F + 传感器
                 │             ▲
                 │             └─ AO3401（负载共享 P-MOS）
                 │
                 └── 电池电压分压 → A0
                 └── USB 检测分压 → GPIO14

主卧额外：
Vsys ── AO3401（PMS 5V 开关）── 5V 升压模块 ── 5V_PMS ── PMS5003
                              ▲
                        2N3904 + GPIO15（高=开，10k 下拉）
```

- USB 插入：负载由 USB 经 SS34 供电，电池只走 TP4056 充电；GPIO14 检测到 VBUS，`deep_sleep.prevent`，设备保持在线。
- USB 拔出：AO3401 导通，电池经 HT7833 给 ESP 供电；下次采样结束后重新深睡。
- 主卧 PMS 的 5 V 从 **Vsys** 取电，不从 OUT+ 取，避免插 USB 时还在吃电池。
- 深睡时 GPIO15 高阻，外部 10k 下拉保证 PMS 开关关断；GPIO15 同时是 ESP8266 boot strap，上电天然为低，PMS 不会在启动时误开。

### 2.2 电池模式时序

```
上电/唤醒
  ├─ 延时 250 ms，等 USB 检测稳定
  ├─ USB 在 → deep_sleep.prevent；否则 allow
  ├─ 采样电池电压
  ├─ 采样气候（AHT20/BMP280 或 BME280），延时 400 ms
  ├─ 读 RTC boot counter
  ├─ 主卧且第 1 次或每 6 次唤醒：
  │    ├─ 等 WiFi + 时间同步
  │    ├─ 23:00–07:00 → 跳过 PMS
  │    └─ 否则：GPIO15 高 → 等 30 s → 等数据 → 再等 5 s → 发布 → GPIO15 低
  ├─ 等 WiFi/API
  ├─ 延时 500 ms 让状态发完
  └─ 电池 <3.50 V → 睡 30 min；否则睡设定间隔
```

### 2.3 USB 在线模式

- `deep_sleep.prevent` 生效，设备常在线；
- `interval: 10min` 刷新气候；主卧另外 `interval: 60min` 采样 PMS（夜间同样跳过）；
- 拔 USB 后等当前脚本结束，二次确认后深睡。

---

## 3. 载板与引脚

### 3.1 一块载板，三种装配

原理图沿用 `hardware/室内天气站` 的 P1（电源/ESP）+ P2（传感器/唤醒），新增 **P3（PMS5003）**。

| 装配 | U5（BMP280 或 BME280） | U4（AHT20） | P3（PMS） | J1/F1（电池） |
|---|---|---|---|---|
| 客厅 | 装（BME280） | 空 | 空 | 装 |
| 主卧 | 装（BMP280） | 装 | 装 | 装 |
| 书房 | 装（BMP280） | 装 | 空 | 装 |

- 载板统一 **80×60 mm**（已定稿）；客厅/书房只空贴 P3 的升压模块 U6 和 8P 座 J3，不为气候站单独再做一版。
- P3 已简化为 U6（4P 排针）+ J3（8P 排母）+ C12/C13/C14 + R16/R17，三块全贴也不到 5 元；客厅/书房把 U6 和 J3 空贴即可。
- 传感器仍经 4P/6P 线引出；AHT20/BME280 不要贴着 TP4056、升压电感和 PMS 出风口。

### 3.2 引脚分配（重要）

| 功能 | 引脚 | 说明 |
|---|---|---|
| I2C SDA | D1/GPIO5 | 不动 |
| I2C SCL | D2/GPIO4 | 不动 |
| USB 检测 | D5/GPIO14 | 保持现有设计；100k/180k 分压 |
| PMS TX → ESP RX | D6/GPIO12 | 1k 串联 + 10k 下拉；9600 软串口 |
| PMS 5V 使能 | D8/GPIO15 | 10k 下拉（boot strap）+ 10k 基极电阻 + 2N3904 + AO3401 |
| 电池采样 | A0 | 470k/100k，4.2 V → 0.737 V |
| 深睡唤醒 | GPIO16 → 470 Ω → RST | 不动 |
| 后备硬件串口 | D7/GPIO13 | 留空；软串口不稳时改硬件 UART |

为什么 PMS 电源用 GPIO15：

- 旧 `weatherstation_zhuwo.yaml` 用 **D0/GPIO16** 控制 PMS 电源；新板 GPIO16 已经接 RST 做深睡唤醒，不能再用。
- 独立 PMS 站的文档用 GPIO14 做 PMS 电源、GPIO4 做 USB 检测；本载板有 I2C（GPIO4/5），GPIO14 继续做 USB 检测，不照搬。
- GPIO15 是 boot strap，必须有 10k 下拉；正好保证上电和深睡时 PMS 关断；GPIO15 高 = 开。
- D7/GPIO13 留空，保留“软串口改硬件串口”的后备路径（届时 `logger: baud_rate: 0`）。

### 3.3 PMS 段

```
Vsys ── 100 µF（C12 钽）── U6 Vin
GND  ── U6 GND
U6 5V ── 5V_PMS ── 470 µF（C13 电解）+ 100 nF（C14）── PMS5003 VCC
GPIO15 ── U6 En            （GPIO15 已有 boot strap 10k 下拉，深睡=关）
```

- 采用 **TPS61023 模块**（实测：黑板、4 焊盘 `Vin / GND / 5V / En`、固定 5 V 输出、17.8 × 11.3 × 5.6 mm、1.0 µH 电感）；比 MT3608 好在**有 EN、输出固定免调、关断是真断电**。
- GPIO15 高（3.3 V）= 使能，输出 5 V；GPIO15 低/高阻（深睡、上电复位）= 关断，TPS61023 关断电流 µA 级，模块自身不耗电，**不需要再串 P-MOS**。
- 省掉的元件：AO3401、2N3904、栅极 100k、基极 10k —— P3 只剩 U6 排针 + J3 + 3 个电容。
- 兜底：到货先量「En 接 GND 时的输入电流」。若 >5 µA（EN 内部有上拉、关不彻底），再在原理图里补上 AO3401（**断输入端**）+ 2N3904 那一套，反正布局前才需要定。
- 5V 输出 470 µF（C13）靠近 PMS 接口；升压输入 100 µF（C12）抑制启动冲击。
- PMS 只接 VCC/GND/TX；RX、SET、RESET 悬空。**不要**在 5 V 断电时把 SET/RESET 接到常开的 3.3 V。
- PMS TX 是 3.3 V 逻辑，1k 串联限制断电回灌；D6 加 10k 下拉（GPIO12 是 boot strap）。
- 备件：原来那块 **MT3608（无 EN、电位器可调）** 不用了，留作备用；若要用它，必须加回 P-MOS 断输入（空载 1–3 mA 会把 110–180 天寿命拉到约 65 天）。

### 3.4 电池输入（单节）

- 三台都只有一个电池输入：J1（JST-PH 2P）经 F1（1812L200，2 A/8 V）接到 `BAT+`/`BAT-`；
- **2026-11-14 取消双节并联**：原计划的 J4/F2 与「主卧 2×18650」一并删除，三台电池配置完全相同；
- 丝印标正负极；引线加 strain relief，插头防反（PH2.0 有防呆，仍按丝印核对）。

---

## 4. 物料清单

### 4.1 整机数量（3 台）

| 模块/器件 | 规格 | 数量 | 说明 |
|---|---|---|---|
| ESP-12F 裸模块 | 安信可 AI-Thinker，24×16 mm，22 个半孔焊盘，无 LDO/串口芯片 | 3（+2 备） | 直接贴焊；天线端净空 |
| TP4056 Type-C 充电保护模块 | DW01A + 8205A，5 V/1 A | 3 | 裸电芯唯一保护；默认 1 A（RPROG 1.2k）；焊盘布局待定，见 7.1.1 的 U2 |
| HT7833-A-EV | SOT-89-3，3.3 V/500 mA，静态 4 µA | 3 | 贴片；IN 10 µF、OUT 470 µF |
| AHT20 单模块 | 4 脚 I2C，VDD 2.0–5 V，0x38 | 2（新买） | 主卧、书房各一 |
| BMP280 模块 | 4 脚 I2C，0x76（SDO 接 GND） | 2（现有） | 主卧、书房继续用 |
| BME280 模块 | 6 脚 I2C，0x76，**与 BMP280 同脚位** | 1（现有） | 客厅；插 U5 |
| PMS5003 | 5 V，UART 9600，8P 线 | 1（现有） | 主卧；接口以实物线序为准 |
| 5 V 升压模块 | **TPS61023 板（固定 5 V、带 En）**，4 焊盘 `Vin/GND/5V/En` | 1 | 主卧 PMS；17.8 × 11.3 × 5.6 mm；不需要调压 |
| AO3401 | SOT-23 P-MOS | 4 | 3 组负载共享 + 1 组 PMS 开关 |
| 2N3906 | SOT-23/TO-92 PNP | 3 | 负载共享栅极驱动 |
| 2N3904 | SOT-23/TO-92 NPN | 4 | 3 组 USB 插入唤醒 + 1 组 PMS 开关 |
| SS34 | SMA 肖特基 | 3 | USB 5V → Vsys |
| PTC 自恢复保险丝 | 1812L200/8GR，2 A/8 V，1812 | 4 | 3 台各 1，主卧第二节约 1 |
| 电池连接器 | JST-PH 2P | 4 | 3 台各 1，主卧第二节约 1 |
| 18650 电池盒 | 单节，外形 **75.6 × 20.9 × 19.7 mm**（实测），外接引线 | 4 个 | 主卧 2 个、客厅 1 个、书房 1 个 |
| 电阻 | 10k、100k、470k、180k、470 Ω、1.2k（备 2.4k）、4.7k（I2C 上拉备用，空贴） | 按 BOM | 1.2k=RPROG 1 A；2.4k=500 mA（降流备用）；4.7k 只在模块无上拉时焊 |
| 电容 | 100 nF（0805 X7R 50 V）、10 µF 0805 X5R（25 V+）、100 µF CASE-C 钽（10 V+）、470 µF φ8 电解（16 V+） | 按 BOM | 见 4.2；本版实装 C2/C12 10 V、C3/C13 16 V、C1 25 V，均满足降额 |
| 编程排针 | 1×6 2.54 mm（TX/RX/GND/3V3/GPIO0/RST） | 3 | 首次 UART 烧录 |
| 按键 | RST / GPIO0 贴片轻触 | 6 | 裸模块没有按键 |
| M2.5 自攻螺钉 | 8/台 | 24 | 载板 4×M2.5×6 盘头/圆头 + 盖板 4×M2.5×10 沉头；孔径 1.7mm 底孔/2.8mm 通孔已定稿，后续外壳沿用 |
| USB 5 V / 2 A 充电头 | 5 V 2 A 单口 | 3 | 1 A 充电；主卧插电测空气质量时 PMS 另需 0.2 A |

说明：

- AHT20、BMP280 各自独立的 4 脚模块接 U4/U5；如果以后换成 AHT20+BMP280 二合一模块，只需接到 U4 或 U5，封装和网络不用改。
- 客厅 BME280 插 **U5**（与 BMP280 完全同脚位：1=VCC、2=GND、3=SCL、4=SDA、5=CSB、6=SDO）；CSB/SDO 悬空即 I2C + 0x76，载板跳线空贴。**原来的 H1 取消**——BME280 与 BMP280 脚位一致，共用 U5 一个位置，客厅装 BME280、主卧/书房装 BMP280，靠装哪个模块区分。
- 全部按 18650 3000 mAh 估算；书房与客厅同容量但间隔放宽到 15 min，留续航余量；实测偏短就把间隔改 20 min，不要靠降充电电流省电。

### 4.2 电容材质与耐压

- **C1 = 10 µF**：0805 X5R 陶瓷（MLCC）；手头 **FH `0805X106K250NT`（10 µF ±10% 25 V X5R，LCSC C40894）可用**（VSYS 最高约 5 V，使用率 20%，不必等 50 V）。HT7833 输入储能/去耦；X5R 在 5 V 下有效容量会掉一半左右，但 C2 100 µF 和 C4 100 nF 兜底，够用。
- **C2 = 100 µF**：CASE-C 6032 钽电容，挂在 VSYS；USB 插入时最高约 4.6–5.0 V。**手头 10 V 可用**（≤50% 降额，正好满足钽电容 50% 规则）；16 V 更稳，下次备料优先。
- **C3 = 470 µF / 16 V**：φ8 贴片铝电解，脚距 9.1/9.3 mm 均可（焊盘外缘留有余量），3.3 V 轨上 16 V 足够；高度约 10.2 mm，仍是整板最高件。
- **C12 = 100 µF**：CASE-C 6032 钽电容，P3 的 VSYS 输入（仅主卧装配）；与 C2 相同，**手头 10 V 可用**。
- **C13 = 470 µF / 16 V**：φ8 贴片铝电解，P3 的 5V_PMS 输出；5 V 轨上 16 V 比原 BOM 的 10 V 余量更大；C14 = 100 nF 0805 X7R 50 V。
- **本版按手头器件装配**：C2/C12 **10 V**、C3/C13 **16 V**、C1 **25 V**，全部满足降额。PCB BOM 仍写 C2/C12 `TAJC107K006RNJ`（6.3 V）、C3 25 V、C13 10 V——下一版在 LCEDA 里改成与实物一致（10 V/16 V/16 V/25 V）。
- 100 nF 全部 0805 X7R 50 V。

---

## 5. 电池

### 5.1 18650

三台统一用 18650（3.7 V 锂离子，满 4.2 V、空 3.0 V），充电、保护、采样、固件三台完全一致；电池外接引线，换电池只换电池盒和 JST 插头。

- 必须是 **3.7 V 锂离子 18650**；**不能用 LiFePO4**（3.2 V 标称、满 3.6 V），TP4056 的 4.2 V 会过充。
- 统一 1 A 充电（按 3000 mAh 约 0.33C）。
- 18650 内阻低，WiFi 发射时压降小；固件仍在连 WiFi 前采样电池，作为低电判据。
- 低电截止 3.50 V；DW01A 过放保护在更低电压兜底。
- 书房原先的 14500 方案作废：容量未知、内阻大、还要占位垫块；统一 18650 后三台电池仓一致。

### 5.2 主卧单节（2026-11-14 取消并联）

- 主卧原计划 2×18650 并联，**已取消**：电池仓、载板、外壳都按单节做，三台完全相同。
- 原因：单节 3000 mAh 在主卧的「10 min 气候 + 60 min PMS（夜间停）」节奏下续航约 **75–90 天**（见 5.4），够一个季度；并联要多一个 JST 座、多一根 2 A 保险丝、多一道压差匹配工序，还让电池仓宽 41.8 mm 挤掉外壳的走线空间。
- 若将来确实要更久：把 PMS 间隔放宽到 120 min（续航翻倍）比并联划算，或加一块小太阳能板。
- 单节仍需：电池盒固定、引线加 strain relief、第一次充电有人值守。

### 5.3 充电电流与 RPROG

| 节点 | 电芯 | 充电电流 | RPROG | 备注 |
|---|---|---|---|---|
| 主卧 | 1×18650 | 1 A | 1.2k | 0.33C；TP4056 热就降 500 mA（2.4k） |
| 客厅 | 1×18650 | 1 A | 1.2k | 0.33C |
| 书房 | 1×18650 | 1 A | 1.2k | 0.33C，与客厅一致 |

三台 RPROG 相同 → 三块 TP4056 模块用出厂值即可，**不需要按节点改电阻**；只有个别台在密闭壳里 1 A 明显过热时才降 500 mA（把模块上的 RPROG 换成 2.4k）。

### 5.4 续航估算

按 18650 3000 mAh、80% 可用容量、每次唤醒 6–10 s/80 mA、PMS 每次 2.0–2.3 mAh 估算；实际按电芯容量折算：

| 节点 | 间隔 | 估算续航 |
|---|---|---|
| 客厅（仅气候） | 5 min | 40–60 天 |
| 客厅（气候 5 min + PMS 60 min 夜间停） | 5 min + PMS 60 min | 25–35 天 |
| 书房 | 15 min | 110–180 天 |
| 书房（改 10 min） | 10 min | 75–120 天 |
| 主卧 | 气候 10 min + PMS 60 min（夜间停） | 75–90 天 |
| 主卧（夜间不停） | 同上 | 60–65 天 |
| 主卧（PMS 30 min） | 气候 10 min + PMS 30 min | 33–40 天 |

主卧能耗大头是 PMS 预热，不是气候采样；气候 10 min 与 5 min 差别约 25 mAh/天。PMS 从 30 min 改 60 min、加夜间停，能把续航拉长近一倍。

---

## 6. 电路细节

### 6.1 电源路径

```
USB-C 5V (TP4056 IN+) ──┬── SS34 ── Vsys ── HT7833 ── 3V3 ── ESP-12F + 传感器
                        │             ▲
                        │             └─ AO3401（D=OUT+, S=Vsys, G）
                        │                       │
                        │                       └─ Q2 2N3906 C（E=USB_5V, B=10k→GND）
                        │                                  │
                        │                                100k → GND
                        │
                        └── 10k 泄放 → GND

电池 + ── PTC ── TP4056 B+      TP4056 OUT+ ── AO3401 D
电池 - ──────── TP4056 B-      TP4056 OUT- ── GND（系统地）
```

- TP4056 模块必须是**带 DW01A + 两个 8205A 保护**的版本。
- 判定带保护的正确方法：板上要有 SOP-8 的 `8205A`/`FS8205A` **和** SOT-23-6 的 `DW01A`/`FS312F` 两颗。8205A 是**低边（负端）保护**，串在 `B-` 与 `OUT-` 之间；`B+` 与 `OUT+` 在板上直连，量到它们通是**正常现象**，不能当作「没有保护」。要验就断电测 `B-`↔`OUT-`（双向都不通），或上电池后测 `B-`↔`OUT-` 应为 0 V 附近且导能。
- 电池 + 经 PTC 接 B+，电池 - 接 B-；负载接 OUT+/OUT-；系统 GND = OUT-。
- **模块接线方式（2026-11-13 定）**：模块不直贴，改用**6 根线 + 载板 1×6 排针**（杜邦 6P）；模块用双面胶/扎带固定在壳体内，Type-C 由模块自身伸出，外壳开孔按模块位置定。线序固定为 `1=USB_5V(IN+)  2=GND(IN-)  3=BAT+  4=BAT-  5=VSYS(OUT+)  6=GND(OUT-)`；模块侧焊在 `IN+`/`IN-`/`B+`/`B-`/`OUT+`/`OUT-` 六个焊盘上。焊前逐根用万用表确认，线两端做相同标记，避免 `IN+` 与 `OUT+` 接反。
- SS34 从 USB 5V 到 Vsys；AO3401 源极接 Vsys、漏极接 OUT+。
- 2N3906 发射极接 USB 5V，基极经 10k 到 GND，集电极接 AO3401 栅极；栅极再经 100k 到 GND。
  - USB 插入：PNP 导通，栅极约 5 V，Vgs 为正，AO3401 关断。
  - USB 拔出：PNP 关断，100k 把栅极拉到 GND，AO3401 导通。
- 只用 10k/100k 分压驱动栅极时 Vgs 接近 0，热态可能微导通；不要省掉 PNP。

### 6.2 采样与检测

| 功能 | 接法 |
|---|---|
| 电池电压 | OUT+ → 470k → A0（TOUT）→ 100k → GND；A0 对 GND 加 100 nF；4.2 V → 0.737 V |
| USB 检测 | USB 5V → 100k → GPIO14 → 180k → GND；5 V 时约 3.2 V；GPIO14 加 100 nF |
| 深睡唤醒 | GPIO16 → 470 Ω → RST |
| I2C | GPIO5 = SDA（D1）、GPIO4 = SCL（D2）；模块自带上拉，载板预留 2×4.7 k 上拉焊盘但**默认空贴**（实测模块无上拉时再焊）；100 kHz |
| 可选 USB 插入唤醒 | USB 5V → 100 nF → 10k → 2N3904 B；B 100k → GND；E GND；C → RST |

**GPIO14 不要开内部下拉**，否则 100k/180k 分压的高电平会被拉到输入阈值以下。

### 6.3 ESP-12F 支持电路

- EN/CH_PD → 10k → 3V3
- GPIO15 → 10k → GND（PMS 开关复用这个下拉）
- GPIO0 → 10k → 3V3，按键到 GND（烧录）
- GPIO2 → 10k → 3V3
- RST → 10k → 3V3；RST → 100 nF → GND；复位按键到 GND
- GPIO16 → 470 Ω → RST
- 3V3 由 HT7833 提供；裸 ESP-12F 没有 LDO/串口芯片。
- 裸模块没有复位/烧录按键，RST 与 GPIO0 各外挂一只轻触开关；首次烧录走 UART 排针。
- 烧录排针：TX / RX / GND / 3V3 / GPIO0 / RST。
- ⚠️ 用 USB 给板子供电时，不要同时把串口适配器的 3.3 V 接到板上 3V3，会倒灌。

### 6.4 网络表（建议）

| 网络 | 连接 |
|---|---|
| `USB_5V` | TP4056 IN+、SS34 阳极、2N3906 E、USB 检测 100k、10k 泄放、可选唤醒 100 nF |
| `VSYS` | SS34 阴极、AO3401 S、HT7833 IN、PMS 开关 P-MOS S、C1 10 µF + C2 100 µF + C12 100 µF（P3） |
| `3V3` | HT7833 OUT、ESP-12F 3V3、传感器 VDD、470 µF + 100 nF |
| `5V_PMS` | 升压 OUT、470 µF、PMS VCC、100 nF |
| `BAT+` | J1/F1 → TP4056 B+ |
| `BAT-` | J1 → TP4056 B- |
| `OUT+` | TP4056 OUT+、AO3401 D、470k 分压上端 |
| `GND` | TP4056 IN-/OUT-、所有模块 GND |
| `A0` | 470k/100k 中点 → ESP-12F TOUT |
| `GPIO14` | 100k/180k 中点 |
| `GPIO15` | 10k 下拉、10k → 2N3904 B |
| `D6` | PMS TX → 1k → GPIO12；10k 下拉 |
| `RST` | 10k 上拉、100 nF、按键、GPIO16（470 Ω）、可选 2N3904 C |
| `SDA/SCL` | GPIO5 / GPIO4 → 模块 4P/6P 接口 |
| `TX/RX` | GPIO1 / GPIO3 → 编程排针 |

---

## 7. PCB 设计约束

- 2 层、1.6 mm FR4、1 oz 铜，嘉立创常规工艺；目标尺寸约 **80×60 mm**（按实测模块调整），4× M2.5 安装孔。
- **ESP-12F 天线净空**：天线端外伸到板边之外；天线正下方与两侧 15 mm 内不铺铜、不走线（含 GND 铜皮）；模块底下可留 GND，但要止于天线根部之前。若机械上无法外伸，就在天线下方开槽。
- **PMS 段**：升压输入电容 → 电感 → 开关管/二极管 → 输出电容的环路尽量小；开关节点不铺铜；升压电感和开关节点远离天线和 AHT20 引线；8P 座放板边，留线缆弯折和 strain relief。
- **5V 路径**：PMS 峰值 100 mA，5V_PMS 走线 ≥0.5 mm；升压输入约 160–200 mA，走线 ≥0.6 mm；电池/充电 1 A 走 ≥1.0 mm 或铺铜。
- **传感器热隔离与通风**：AHT20/BMP280/BME280 经排线放在壳体进风区，远离 TP4056、升压电感、ESP-12F 天线和充电大电流路径；AHT20 湿度需要空气流通，不能完全密封。
- **USB-C 在板边**：U2（TP4056 接口，排针/直贴待定）放板边，使 Type-C 座伸出板边；模块 LED 可见。
- **电池接口**：J1 放板边，丝印标极性；PTC 靠近座子。
- 功率地与信号地单点汇合；A0/USB 分压靠近 ESP，远离升压/充电环路。
- 丝印标出模块引脚、电池极性、3V3/GND、5V_PMS、GPIO15、D6、警告；测试点留焊盘。

### 7.1 画板前置清单（开工门槛）

每一项都绑定某个封装或板框尺寸，缺一项就可能整板报废。

> **以原理图为准**：载板对应 `hardware/室内天气站/` 的 P1 + P2 + 新增 P3。除 ESP-12F 裸模块直接贴焊外，其余模块都经 2.54 mm 排针/端子接入，所以要量的是**排针位置**、**ESP-12F 焊盘与天线朝向**和**引出线怎么走**。

#### 7.1.1 器件与实物尺寸（必须实测）

| 位号 | 原理图器件 | 封装 | 原理图当前引脚 | 必须实测/确认 |
|---|---|---|---|---|
| U2 | HW-373 V1.2.1 TP4056 模块（**6 根线外接，不直贴**） | 载板 1×6 排针 2.54；模块侧焊线 | 1=USB_5V(IN+) 2=GND(IN-) 3=BAT+ 4=BAT- 5=VSYS(OUT+) 6=GND(OUT-) | 实测（2026-11-13，仅用于外壳开孔与固定，**不再需要自建封装**）：板 29.3 × 17.5 mm；端部 4 焊盘间距 4.667 mm（非 2.54）；`IN±` 中心距 14 mm、与端部两外焊盘同列；焊盘 ⌀2.3 / 孔 ⌀1.3；4 个角孔都是焊盘、靠 Type-C 的两个是 `IN+`/`IN-`（`IN-` = GND）；Type-C 座中心距板边 2.3 mm、板面到座顶 4.0 mm（座出板边约 1.4 mm） |
| U3 | HT7833-A-EV（芯片） | SOT-89-3 | 1=GND, 2=VSYS(IN), 3=3V3(OUT) | IN/GND/OUT 与 SOT-89 引脚（含 TAB）一致；散热焊盘面积 |
| U4 | 1×4P 直插 2.54（AHT20） | CONN-TH_4P-P2.54 | 1=VIN(3V3), 2=GND, 3=SCL, 4=SDA | 已实测：11×15 mm、4 孔 2.54 间距、⌀1.0 孔 / ⌀1.8 焊盘、方焊盘=1=VIN；丝印顺序 **VIN GND SCL SDA**（与旧假设的 SCL 在 1 脚不同，网络要按此重排）；板载 472（4.7 k）排阻 + 662K（XC6206 3.3 V LDO）+ 一颗 6 脚芯片；**上电实测 SDA/SCL 空闲均 ≈3.3 V，确认自带 4.7 k 上拉**，载板 4.7 k 保持空贴。带针总高约 **10 mm**（针尖到模块顶面）；U4 保持 1×4 排针，既能直插模块，也能插 4P 排线把模块挪到通风口 |
| U5 | 1×6P 直插 2.54（BMP280，**实测 6 脚**） | CONN-TH_6P-P2.54 | 1=VCC(3V3) 2=GND 3=SCL 4=SDA **5=CSB**（经 0 Ω 跳线到 3V3）**6=SDO**（经 0 Ω 跳线到 GND）；两个跳线**默认空贴** | 实测 14.8 × 11.7 mm、带针高 11.1 mm；丝印 `VCC GND SCL SDA CSE SDC`（`CSE`≈`CSB`、`SDC`≈`SDO`，与常见 GY-BMP280 的 `VCC GND SCL SDA CSB SDO` 顺序一致）；I2C 模式要求 CSB 拉高、SDO 决定 0x76/0x77，**实测：模块 CSB/SDO 悬空时 I2C 正常工作**（说明板载 CSB 上拉、SDO 下拉都在，地址 0x76），故两个跳线位保持空贴；将来要 0x77 才焊 SDO→3V3 |
| H1 | **已取消**（BME280 与 BMP280 同脚位，共用 U5） | — | — | 2026-11-13：BME280 实测 15.2 × 11.3 mm、6 脚与 BMP280 一致；客厅在 U5 位置装 BME280 |
| U6 | **TPS61023 升压板**（4 焊盘 `Vin / GND / 5V / En`，固定 5 V，17.8 × 11.3 × 5.6 mm） | 载板 **1×4P 直插 2.54**，模块用 4 根线外接 | 1=`VSYS` 2=`GND` 3=`5V_PMS` 4=`GPIO15`(En) | 模块装壳体内（双面胶），不直贴载板；到货先量 En 关断电流 |
| J1 | PH2.0 2P 电池座 | CONN-TH_2P-P2.00 | 1=BAT_RAW, 2=BAT- | 出线方向、插头高度、丝印正负极 |
| J2 | 1×6 弯排针（烧录） | HDR-TH_6P-P2.54-V-M-2 | 1=TX, 2=RX, 3=GND, 4=3V3, 5=GPIO0, 6=RST | 弯针朝向（烧录时线不压板）、间距 |
| J3 | PMS 转接板接口（实物：`GY1705A01` 1.25T→2.54 转接板，8P 2.54 右弯公针，丝印 `NC NC RST TXD RXD SET GND VCC`） | **CONN-TH_8P-P2.54 排母（母）** | 载板只接 3 根：**pin1=VCC→`5V_PMS`、pin2=GND→`GND`、pin5=TXD→`D6`(1k 串)；pin3/4/6 空焊盘（备 SET/RXD/RST 测试点），pin7/8=NC 不接** | PMS5003 本体脚序（datasheet）：1=VCC 2=GND 3=SET 4=RXD 5=TXD 6=RESET 7/8=NC；转接板丝印与此逆序对应，**pin1 必须标在 VCC 端**。反插无害：另一端两脚是 NC，旋转 180° 只会没电不会反接烧机；**转接板必须外置**；J3 只插 8P 2.54 母对公排线（公端进 J3、母端进转接板），或去掉转接板用 1.25T→2.54 公头线直接插 J3；别用单根杜邦 |
| F1 | 1812L200/8GR PTC | 1812 | 串在 J1 与 BAT+ 之间 | 与座子距离、焊盘 |
| SW1/SW2 | 3.9×3×2 mm 立贴轻触 | SW-SMD_L3.9-W3.0-P4.45 | SW1: 1=RST, 2=GND；SW2: 1=GPIO0, 2=GND | 侧按操作面朝向、外壳开孔位置 |
| U1 | 裸 ESP-12F 模块（直接贴焊） | WIFIM-SMD_ESP-12F | 半孔焊盘：RST/EN/GPIO0/2/4/5/12/13/14/15/16/TX/RX/VCC(3V3)/GND；对端 6 个 flash 脚（SCLK/MOSI/MISO/CS0/GPIO9/GPIO10）**不接、不铺铜** | 已实测：外形 24×16 mm（含半孔）、22 个半孔、**2.0 mm 间距**、焊盘约 1.0×2.0 mm、半孔 ⌀0.8–1.0；**天线在那条 16 mm 短边、与 TXD0/RST 同一端**（RF 端），天线区深约 6 mm，屏蔽罩朝上；**厚度 3.0 mm（已实测）**。焊盘长度决定悬出板边的距离 |
| C3 | 470 µF/16 V 贴片铝电解（φ8，脚距 9.1/9.3 mm 均可） | CAP-SMD_BD8.0… | — | 高度（限制整板厚度） |

- ESP-12F 模块（2026-11-13 实测）：外形 24×16 mm、22 个半孔、2.0 mm 间距、焊盘约 1.0×2.0 mm、半孔 ⌀0.8–1.0；丝印引脚名与标准 ESP-12F 一致（一侧 TXD0/RXD0/GPIO5/GPIO4/GPIO0/GPIO2/GPIO15/GND，另一侧 RST/ADC/EN/GPIO16/GPIO14/GPIO12/GPIO13/VCC）；**天线端与 TXD0/RST 同端**，天线区深约 6 mm；对端 6 个 flash 脚不接。厚度 3.0 mm（已实测）。
- 电容材质：C1 10 µF 0805 X5R/X7R MLCC（25 V 可用，50 V 更稳）；C2/C12 100 µF CASE-C 6032 钽电容（10 V 满足 50% 降额，16 V 更稳）；C3 470 µF/16 V 与 C13 470 µF/16 V φ8 贴片铝电解；0805 / CASE-C / φ8 三种封装互不通用。
- AHT20 模块（2026-11-13 实测）：11×15 mm、单排 4 孔 2.54、⌀1.0 孔 / ⌀1.8 焊盘、方焊盘 = 1 = VIN；丝印 VIN GND SCL SDA；板载 472（4.7 k）排阻、662K（XC6206 3.3 V LDO）、一颗 6 脚芯片和 103；AHT20 芯片面朝上、带一个 ⌀2.2 左右的安装孔。**上电实测 SDA/SCL 空闲均 ≈3.3 V → 自带 4.7 k 上拉确认**；带针总高约 10 mm。
- BMP280 模块（2026-11-13 实测）：14.8 × 11.7 mm、**6 脚 2.54**、带针高 11.1 mm；丝印 `VCC GND SCL SDA CSE SDC`（`CSE`≈CSB、`SDC`≈SDO，顺序与常见 GY-BMP280 的 `VCC GND SCL SDA CSB SDO` 一致，第 5 脚 CSB、第 6 脚 SDO）。载板 U5 改 1×6，`CSB`→3V3、`SDO`→GND 各留一个 0 Ω 跳线位（**默认空贴**：模块在实际使用中 CSB/SDO 悬空即为 I2C + 0x76，说明板载已有上拉/下拉，别并联重复）。BME280 模块待实测（通常 0x76）。
- PMS5003：核对 8P 线序、连接器规格、VCC/GND/TX 位置、线长和弯折方向；线和端子逐根用万用表确认，不按颜色。
- 18650：电芯直径/长度（φ18.3–18.5 mm、65.0±0.5 mm）、电池座尺寸、固定方式；引线进 J1 的方向。
- 升压模块：输入/输出引脚、尺寸、安装方式、输出调到 5.0 V 后的纹波；关断时是否彻底断电。
- 统一记录格式：**长×宽×高、焊盘间距与顺序、连接器出线方向、离板高度**——直接作为 EasyEDA 封装与 3D 干涉依据。

#### 7.1.2 板框的三条硬约束

1. **共用外壳内部净尺寸**（内壁到内壁，考虑拔模斜度）→ 外形上限；外壳已按 1×18650 + PMS 定稿，见第 9 节；
2. **安装柱位置与高度** → 4×M2.5 孔坐标、底面元件允许高度；
3. **USB-C 开孔位置与中心高度** → TP4056 模块改为 6 根线外接后，模块位置不再受载板约束，开孔只需躲开载板与电池（模块可贴在壳体底部靠开孔处）；**开孔中心高度与模块固定方式要在布局/壳体设计前定**。

另外两项一起定：**PMS 进出风口位置**（决定 P3/8P 座放哪一侧）、**天线朝向**（不得对金属件或电池）。

#### 7.1.3 电池与外壳

- 电池座固定方式（粘壳内 / 卡座）；引线从哪个方向进 J1；
- 布局分区顺序：`J1 → F1 → U2(BAT+/OUT+) → Q1/D1 → U3 → 3V3`，大电流路径尽量短直；
- AHT20/BMP280 放在盖板通风槽正下方，不吸入充电热；PMS 在盒外，其排线只在背板出线口附近经过。

#### 7.1.4 工艺参数

| 项 | 取值 |
|---|---|
| 层数 / 板厚 / 铜厚 | 2 层 / 1.6 mm / 1 oz |
| 最小线宽、间距 | 0.127 mm / 0.127 mm（嘉立创标准） |
| 过孔 | 0.3 mm 孔 / 0.6 mm 焊盘，孔环 ≥0.13 mm |
| 板边铜距 | ≥0.3 mm |
| 贴片方式 | 嘉立创贴片（BOM + 坐标文件；无源件均为 Basic）或全手焊 |
| 板下通风长槽 | 属于铣槽，下单时勾选并给尺寸 |
| 表面处理 | 沉金或喷锡，颜色不限 |

#### 7.1.5 EDA 侧开工顺序

1. 打开 PCB1，先画**板框 + 4 个定位孔**；
2. `easyeda pcb import-changes` 导入 P1 + P2 + P3 的全部器件；
3. `easyeda pcb config` 设设计规则，给 `USB_5V/VSYS/3V3/5V_PMS/GND/BAT+/OUT+` 建电源网络类；
4. 布局 → **用户确认** → 再布线（确认前不做整板布线）；
5. 壳体未定时，先做“模块摆放验证板”：80×60 矩形 + 4×M2.5，按实测外形摆一遍并导出正反面图看干涉，**先不布线**；壳体尺寸确定后只改板框和孔位，封装与网络不动。

---

## 8. 固件方案（工作间/客厅已实现，2026-11-25）

新配置**自包含电池逻辑**，不再使用 `weatherstation/base.yaml`、旧房间软链接和 MQTT/Domoticz。WiFi/API 用新的 `common/base_battery.yaml`，不直接复用 `common/base.yaml`（后者带 `captive_portal`，电池节点 WiFi 失败时会开 AP 持续耗电）。

### 8.1 文件结构

```
common/base_battery.yaml                 # WiFi/API/OTA/logger，无 captive_portal
common/restart_button.yaml               # Restart 按钮（各房间 button: 列表里 include）
weatherstation_battery/
  power.yaml                             # deep_sleep、globals、battery、USB 检测、USB 唤醒
  sensors/
    battery.yaml                         # A0 电池电压
    battery_percent.yaml                 # 电量 template（`- !include` 每个文件必须是 mapping，所以拆开）
    aht20.yaml                           # AHT20 0x38
    bmp280.yaml                          # BMP280 0x76，温度 internal
    bme280.yaml                          # 客厅 BME280 0x76
    pms5003_raw.yaml                     # PMS 原始值 internal（避开预热垃圾）
    pms5003_pm25.yaml                    # PM2.5 template，沿用旧 sensor id
    pms5003_pm10.yaml                    # PM10 template，沿用旧 sensor id
  usb_power.yaml                         # USB 检测（气候版）
  usb_power_pms.yaml                     # 客厅/主卧版，拔 USB 时多等 measure_pms
  pms_control.yaml                       # uart、GPIO15 开关、SNTP、boot_count
weatherstation_livingroom_battery.yaml
weatherstation_zhuwo_battery.yaml
weatherstation_gongzuojian_battery.yaml
```

`measure_pms` 脚本写在房间顶层 YAML 的 `script:` 里，不放进 `pms_control.yaml`：两个文件都定义 `script:` 时，YAML 的 `<<:` 合并会让显式 `script:` 覆盖 include 里的，导致脚本丢失。

### 8.2 公共配置

`common/base_battery.yaml`：

```yaml
wifi:
  ssid: !secret wifi_ssid
  password: !secret wifi_password
  fast_connect: true
  reboot_timeout: 0s

logger:
  level: INFO

api:
  reboot_timeout: 0s

ota:
  platform: esphome

text_sensor:
  - platform: wifi_info
    ip_address:
      name: "IP Address"
    ssid:
      name: "Connected SSID"
    mac_address:
      name: "MAC Address"
```

`common/restart_button.yaml` 单独放重启按钮，因为 `button:` 只能有一个来源；各房间在顶层 `button:` 列表里 `- !include` 它，再加自己的按钮。客厅/主卧额外有 `Sample PMS`，按一下立刻执行 `measure_pms`，用于 bring-up。

- 不启用 `captive_portal`；WiFi 失败时电池模式直接睡，USB 模式等下次人工处理。
- `api: reboot_timeout: 0s`：深睡设备不需要 API 重连超时重启。
- 设备名沿用旧 NodeMCU 的 `weatherstation-<room>`，传感器名也沿用旧名字（如 `Gong Zuo Jian Temperature`/`Pressure`/`Humidity`），这样换板后 entity_id 不变，仪表盘和自动化不用改。
- **HA 不会因为同名就复用旧设备**：ESPHome 集成按 **MAC 地址** 建 config entry / device，新板换了 ESP-12F 就是新 MAC，必然生成新设备条目。要“不出现第二台设备”，必须先把旧条目删掉：旧板断电 → HA 里删除旧 ESPHome 设备 → 新板插 USB 保持唤醒 → HA 自动发现（或按 IP 手动添加）。旧设备在线时不要用同一主机名，会抢 mDNS。
- 旧设备删除后，新实体按相同名字生成相同的 entity_id；recorder 历史按 entity_id 延续，长期统计一般也能接上。电池电压/电量/USB 电源是旧设备没有的新实体，会作为同一设备下的新 entity 出现。
- 主机名都在 31 字符以内（`weatherstation-gongzuojian` 27、`weatherstation-livingroom` 25、`weatherstation-zhuwo` 19），不需要 `-batt` 缩写，也不再需要 `friendly_name` 覆盖。

### 8.3 传感器

客厅（BME280）：

```yaml
# bme280.yaml
platform: bme280_i2c
id: bme280_1
address: 0x76
update_interval: never
temperature:
  name: "${location_name} Temperature"
  oversampling: 16x
  accuracy_decimals: 1
pressure:
  name: "${location_name} Pressure"
  oversampling: 16x
  accuracy_decimals: 1
humidity:
  name: "${location_name} Humidity"
  oversampling: 16x
  accuracy_decimals: 1
```

主卧/书房（AHT20 + BMP280）：

```yaml
# aht20.yaml
platform: aht10
id: aht20_1
variant: AHT20
address: 0x38
update_interval: never
temperature:
  name: "${location_name} Temperature"
  accuracy_decimals: 1
humidity:
  name: "${location_name} Humidity"
  accuracy_decimals: 1
```

```yaml
# bmp280.yaml
platform: bmp280_i2c
id: bmp280_1
address: 0x76
update_interval: never
temperature:
  name: "${location_name} Temperature (BMP280)"
  internal: true        # 不建第二个温度实体
  oversampling: 16x
pressure:
  name: "${location_name} Pressure"
  oversampling: 16x
  accuracy_decimals: 1
```

- I2C：`sda: GPIO5`、`scl: GPIO4`、`frequency: 100kHz`、`scan: false`；首次 bring-up 临时改 `scan: true`，应看到 0x38 + 0x76。
- 所有传感器 `update_interval: never`，由脚本显式 `component.update`；否则清醒窗口内会重复发布。
- AHT20/BMP280/BME280 模块自带 I2C 上拉（AHT20 实测：板载 472 = 4.7 k 排阻，上电后 SDA/SCL 空闲均 ≈3.3 V，另有 662K = XC6206 3.3 V LDO），载板预留 4.7 k 焊盘但**保持空贴**；两个 4 脚模块并联时上拉约 2–5 kΩ，100 kHz 可用。
- AHT20 模块的 LDO 在 VIN=3V3 时工作在 dropout，输出约 3.2 V；AHT20 本身 2.0–5.5 V 可用，不影响读数。静态电流（LDO 1–2 µA + AHT20 睡眠 ~0.25 µA）远小于 35–50 µA 的深睡预算。
- 唤醒后延时 400 ms 覆盖 AHT20 首读（80 ms）+ BMP280（76 ms）/BME280（113 ms）。

### 8.4 PMS5003

```yaml
# pms_control.yaml（客厅/主卧）：uart/time/switch；measure_pms 放在顶层 script 里
uart:
  rx_pin: GPIO12
  baud_rate: 9600

time:
  - platform: sntp
    id: sntp_time
    timezone: Asia/Shanghai
    servers:
      - ntp.aliyun.com

switch:
  - platform: gpio
    pin: GPIO15
    id: pms_power
    internal: true
    restore_mode: ALWAYS_OFF

script:
  - id: measure_pms
    mode: single
    then:
      - wait_until:
          condition:
            wifi.connected:
          timeout: 10s
      - wait_until:
          condition:
            time.has_time:
              id: sntp_time
          timeout: 5s
      - if:
          condition:
            lambda: |-
              if (!id(sntp_time).now().is_valid()) return false;
              int h = id(sntp_time).now().hour;
              return (${night_start} < ${night_end})
                ? (h >= ${night_start} && h < ${night_end})
                : (h >= ${night_start} || h < ${night_end});
          then:
            - logger.log: "Night window: skip PMS"
          else:
            - switch.turn_on: pms_power
            - delay: 30s
            - wait_until:
                condition:
                  lambda: 'return id(pm_2_5_raw).has_state();'
                timeout: 15s
            - delay: 5s
            - lambda: |-
                id(pm_1_0).publish_state(id(pm_1_0_raw).state);
                id(pm_2_5).publish_state(id(pm_2_5_raw).state);
                id(pm_10_0).publish_state(id(pm_10_0_raw).state);
            - switch.turn_off: pms_power
```

```yaml
# pms5003.yaml（sensor 列表项）
- platform: pmsx003
  type: PMSX003
  update_interval: 0s       # 主动连续模式；不要设 >=30s 的被动模式
  pm_1_0:
    id: pm_1_0_raw
    internal: true
    accuracy_decimals: 0
  pm_2_5:
    id: pm_2_5_raw
    internal: true
    accuracy_decimals: 0
  pm_10_0:
    id: pm_10_0_raw
    internal: true
    accuracy_decimals: 0
- platform: template
  id: pm_1_0
  name: "PM1.0"
  unit_of_measurement: "µg/m³"
  accuracy_decimals: 0
  state_class: measurement
  update_interval: never
- platform: template
  id: pm_2_5
  name: "PM2.5"
  unit_of_measurement: "µg/m³"
  accuracy_decimals: 0
  device_class: pm25
  state_class: measurement
  update_interval: never
- platform: template
  id: pm_10_0
  name: "PM10"
  unit_of_measurement: "µg/m³"
  accuracy_decimals: 0
  device_class: pm10
  state_class: measurement
  update_interval: never
```

- 原始传感器 `internal` 是为了**避开预热阶段的垃圾值**；稳定后一次性 copy 到 template。
- 工程里按 `- !include` 的要求拆成三个 mapping 文件：`pms5003_raw.yaml`、`pms5003_pm25.yaml`、`pms5003_pm10.yaml`；PMS 只保留旧的 PM2.5/PM10 两个实体，不新增 PM1.0。
- `pmsx003` 启动时一定会发一次“主动模式”命令，即使 `update_interval: 0s`；ESP8266 软串口没配 `tx_pin` 会按字节刷 `UART doesn't have TX pins set!`。工程里把留空的 GPIO13 配成占位 TX（不接线），PMS 仍然只读。
- 采集动作拆成两个脚本：`sample_pms` 只负责开 5V、预热、收帧、发布、断电；`measure_pms` 负责等 WiFi/SNTP、判断夜间，然后调用 `sample_pms` 并等它结束。客厅/主卧的 `Sample PMS` 按钮直接调 `sample_pms`，所以夜间也能手动强制采一次。
- **深睡会清空 template 状态**：每次唤醒都是重启，非 PMS 唤醒时 PM2.5/PM10 没有新值，HA 会显示 unknown。客厅把上次 PM 值和 magic 写进 RTC user memory（block 1/2/3，block 0 是 boot_count），`on_boot` 先取回并 publish，这样每 5 min 唤醒都有值；`Sample PMS` 采到第一帧后写入，首次刷机后按一次即可播种。
- 30 s 预热是默认；旧 zhuwo 站 20 s 能出数据，实测稳定后缩到 20 s，60 min 间隔下每天省约 10 mAh。
- 夜间停依赖 SNTP；每次深睡唤醒都要重新同步，最多等 5 s。同步失败时按“非夜间”处理，照常采样。
- 不想要夜间停：把 `night_start` / `night_end` 设成相同值（如 `0` / `0`），或删掉 `time` 块和夜间判断。
- SET/RESET 悬空；只接 VCC/GND/TX；PMS RX 不接。

### 8.5 电池、USB 与深睡

```yaml
# battery.yaml（电压）
- platform: adc
  pin: A0
  id: battery_voltage
  name: "Battery Voltage"
  update_interval: never
  samples: 16
  sampling_mode: avg
  # ESP8266 ADC 固定 0-1 V，不能写 attenuation
  # 分压标称 5.7；再乘 ${battery_cal} 做单板校准（工作间实测 4.23 -> 4.14）
  # 插 USB 充电时 OUT+ 比电芯端高约 0.1 V，校准要拔 USB 量 OUT+ 对 GND
  filters:
    - multiply: 5.7          # (470k + 100k) / 100k
    - multiply: ${battery_cal}
  on_value:
    then:
      - lambda: |-
          float v = x;
          // USB 插入充电时 OUT+ 被 TP4056 抬到浮点电压附近，不是电芯电压，电量不可信：
          // 每次充电只发布一次 NaN（HA 显示不可用），不要保留上一次的旧值。
          static bool charging = false;
          if (id(usb_power).state) {
            if (!charging) {
              id(battery_percent).publish_state(NAN);
              charging = true;
            }
            return;
          }
          charging = false;
          float pct;
          if (v >= 4.15f) pct = 100.0f;
          else if (v >= 3.60f) pct = 20.0f + (v - 3.60f) / 0.55f * 80.0f;
          else if (v >= 3.30f) pct = 5.0f + (v - 3.30f) / 0.30f * 15.0f;
          else if (v >= 3.00f) pct = (v - 3.00f) / 0.30f * 5.0f;
          else pct = 0.0f;
          if (pct < 0.0f) pct = 0.0f;
          if (pct > 100.0f) pct = 100.0f;
          id(battery_percent).publish_state(pct);

# battery_percent.yaml（电量 template）
- platform: template
  id: battery_percent
  name: "Battery Level"
  unit_of_measurement: "%"
  device_class: battery
  state_class: measurement
  accuracy_decimals: 0
  update_interval: never
```

实际工程里拆成 `battery.yaml` 和 `battery_percent.yaml` 两个文件：ESPHome 的 `- !include` 要求每个文件本身是 mapping，不能直接放一个两元素的 list。

`battery_cal` 是**单板**校准系数，放在各房间顶层 YAML 的 `substitutions:` 里（工作间 `0.9787`，即 4.14/4.23；客厅 `0.9709`，即 4.175/4.30）。换 ESP 模块或换分压电阻都要重测：拔 USB、等电压稳定，万用表量 OUT+ 对 GND，`battery_cal = 万用表值 / HA 读数`。没校准时填 `1.0`。工作间校准后复测：OUT+ 4.131 V 对 HA 4.12 V，差 11 mV（0.27%），已足够，不再追。剩余误差主要来自 1% 分压电阻和 ADC 噪声。

```yaml
# usb_power.yaml（气候版；主卧版在 on_release 里再多等 measure_pms）
platform: gpio
pin:
  number: GPIO14
  mode: INPUT
id: usb_power
name: "USB Power"
device_class: plug
filters:
  - delayed_on_off: 100ms
on_press:
  - deep_sleep.prevent: deep_sleep_1
  - logger.log: "USB connected: staying awake"
on_release:
  - delay: 500ms
  - if:
      condition:
        binary_sensor.is_off: usb_power
      then:
        - wait_until:
            condition:
              not:
                script.is_running: measure_climate
            timeout: 60s
        - delay: 500ms
        - if:
            condition:
              binary_sensor.is_off: usb_power
            then:
              - deep_sleep.enter: deep_sleep_1
```

```yaml
# power.yaml
globals:
  - id: boot_count
    type: uint32_t
    restore_value: no

deep_sleep:
  id: deep_sleep_1
  sleep_duration: ${sleep_duration}
  # 不要设 run_duration：prevent 生效时 begin_sleep 会忙循环
```

- `deep_sleep.enter` 会绕过 `prevent`，所以拔 USB 后要二次复查。
- 低电（<3.50 V）且 USB 不在：跳过 PMS，睡 30 min；气候采样仍可保留（代价很小）。
- 主卧拔 USB 时等 `measure_pms` 结束再睡，避免 PMS 半途断电。

### 8.6 主卧完整示例

```yaml
substitutions:
  devicename: weatherstation
  location_id: zhuwo
  location_name: "Zhu Wo"
  sleep_duration: 10min
  climate_interval: 10min
  battery_cal: "1.0"       # 每块板实测后改成 万用表值/HA读数
  pms_interval: 60min
  pms_interval_wakes: "6"
  night_start: "23"
  night_end: "7"

<<: !include common/base_battery.yaml
<<: !include weatherstation_battery/power.yaml
<<: !include weatherstation_battery/pms_control.yaml

esphome:
  name: ${devicename}-${location_id}
  on_boot:
    priority: -100
    then:
      - delay: 250ms
      - if:
          condition:
            binary_sensor.is_on: usb_power
          then:
            - deep_sleep.prevent: deep_sleep_1
          else:
            - deep_sleep.allow: deep_sleep_1
      - script.execute: measure_climate
      - lambda: |-
          uint32_t count = 0;
          ESP.rtcUserMemoryRead(0, &count, sizeof(count));
          if (count == 0xFFFFFFFF || count > 1000000) count = 0;
          count++;
          ESP.rtcUserMemoryWrite(0, &count, sizeof(count));
          id(boot_count) = count;
      - if:
          condition:
            lambda: 'return id(boot_count) == 1 || (id(boot_count) % ${pms_interval_wakes}) == 0;'
          then:
            - script.execute: measure_pms
      - wait_until:
          condition:
            wifi.connected:
          timeout: 15s
      - wait_until:
          condition:
            api.connected:
          timeout: 10s
      - delay: 500ms
      - if:
          condition:
            binary_sensor.is_off: usb_power
          then:
            - wait_until:
                condition:
                  not:
                    script.is_running: measure_pms
                timeout: 90s
            - delay: 500ms
            - if:
                condition:
                  lambda: 'return id(battery_voltage).has_state() && id(battery_voltage).state < 3.50;'
                then:
                  - deep_sleep.enter:
                      id: deep_sleep_1
                      sleep_duration: 30min
                else:
                  - deep_sleep.enter: deep_sleep_1

esp8266:
  board: nodemcuv2

i2c:
  sda: GPIO5
  scl: GPIO4
  scan: false
  frequency: 100kHz

script:
  - id: measure_climate
    mode: single
    then:
      - component.update: battery_voltage
      - component.update: aht20_1
      - component.update: bmp280_1
      - delay: 400ms

sensor:
  - !include weatherstation_battery/sensors/battery.yaml
  - !include weatherstation_battery/sensors/battery_percent.yaml
  - !include weatherstation_battery/sensors/aht20.yaml
  - !include weatherstation_battery/sensors/bmp280.yaml
  - !include weatherstation_battery/sensors/pms5003_raw.yaml
  - !include weatherstation_battery/sensors/pms5003_pm25.yaml
  - !include weatherstation_battery/sensors/pms5003_pm10.yaml

binary_sensor:
  - !include weatherstation_battery/usb_power_pms.yaml

interval:
  - interval: ${climate_interval}
    startup_delay: ${climate_interval}
    then:
      - script.execute: measure_climate
  - interval: ${pms_interval}
    startup_delay: ${pms_interval}
    then:
      - script.execute: measure_pms
```

### 8.7 客厅/书房差异

| 项 | 客厅 | 书房 |
|---|---|---|
| 传感器文件 | `bme280.yaml` | `aht20.yaml` + `bmp280.yaml` |
| `measure_climate` | `component.update: bme280_1` + 400ms | `component.update: aht20_1` + `component.update: bmp280_1` + 400ms |
| `sleep_duration` | 5min | 15min |
| `climate_interval` | 5min | 15min |
| PMS | 有：`pms5003_raw` + PM2.5/PM10 template，60 min、夜间停，第 1/每 12 次唤醒采 | 无 |
| USB 检测 | `usb_power_pms.yaml` | `usb_power.yaml` |
| 按钮 | Restart + `Sample PMS` | Restart |
| `on_boot` | 含 boot_count/PMS 块，睡前等 `measure_pms` | 只采气候 |
| `interval` | 气候 + PMS（USB 在线时） | 只保留气候 |

### 8.8 行为说明

- 电池模式：每次唤醒采样 → 连 WiFi/API → 发布 → 睡；主卧第 1 次/每 6 次唤醒多采一次 PMS。
- USB 模式：`deep_sleep.prevent` 生效，设备常在线；`interval` 重复采样；主卧 PMS 夜间同样跳过。
- 纯 API 无 retain：HA 10 s 内没连上，本次数据会丢；不能接受就再加 MQTT retained（会增加复杂度和功耗）。
- **`interval` 必须写 `startup_delay`**：ESPHome 的 interval 首次触发落在启动后 0–5 s 内随机位置，不写 `startup_delay` 时，电池节点每次唤醒都会被 interval 再采一次；PMS 的 60 min interval 更会变成“每次唤醒都采”。客厅/书房都写成 `startup_delay: ${climate_interval}` / `${pms_interval}`。
- 深睡时 HA 会把设备标为不可用，这是预期行为；醒来后实体更新。
- 旧 NodeMCU 的 Domoticz/MQTT 配置保留到新板验证完成；之后删除旧设备条目。

---

## 9. 外壳

> **v2 第二版（2026-12-03，PMS5003 内嵌）**：新增文件 `hardware/enclosure/weatherstation-box-v2.scad`，导出 `base-v2.stl`/`lid-v2.stl`，把 PMS5003 收进盒内最底层（进出风面朝底板），电池座移到 PMS 上方贴背板，载板依旧挂盖板支柱下。v1（`weatherstation-box.scad`，PMS 外挂）保留，两套独立文件不覆盖。v2 布局/通风/尺寸见下方「### 9.3 v2 内嵌 PMS（2026-12-03）」。

三台**共用一种外壳**，已按「1×18650 + 载板 + 外挂 PMS」定稿（v1），模型在 `hardware/enclosure/`（OpenSCAD + STL）。

- **主卧**：单节 18650 电池仓 + 载板 + **盒外** PMS；PMS 不能闷在密封腔里，改为盒外挂件（已定），只用 8P 排线进箱，风机热和灰尘都不进箱；**GY1705A01 转接板也留在盒外**（安装高度 ≥26 mm，盒内实际净空只有 18.2 mm）。
- **客厅**：同一外壳、同一电池仓，**PMS 也外挂**（2026-11-25 起），背板 **22×12** 出线口走 8P 排线。
- **书房**：与客厅同壳同电池仓，不装 PMS；背板出线口用胶塞或贴片封住。
- **传感器区**：AHT20/BMP280/BME280 插在载板 U4/U5 排针上，正对盖板通风槽（模块朝内装），AHT20 感测孔朝上；AHT20 不能完全密封，靠盖板竖槽自然对流。载板顶面到盖板内表面 **19.4 mm**，扣盖板唇边 1.2 mm 后实际净空 **18.2 mm**；AHT20 带针 10 mm、BMP280 带针 11.1 mm 仍留足余量。**PMS 转接板安装高度 ≥26 mm，不能放盒内**，必须外置。
- **USB-C 开孔**：TP4056 模块用 6 根线外接，模块底面垫到总高 **6 mm**（垫块约 4.9 mm + 1.1 mm VHB）贴在载板前侧（模块位禁布区），Type-C 从**左壁**伸出；左壁做 14×8×2.2 凹槽 + 10.5×4.5 通孔，中心高 **39.8 mm**（2026-11-26 修正，原 37.4 漏算 `floor_th`），插头包胶停在凹槽里。模块两颗 LED 经盖板 2 个 Φ3 导光孔可见。
- **按键/烧录孔**：RST、GPIO0、UART 排针可访问。
- **天线**：ESP-12F 天线朝向**右壁内表面**（距 12.5 mm 实体塑料），两侧 15 mm 内不铺铜、不走线；升压板和 PMS 都远离天线端。
- **充电热**：主卧 1 A 充电时 TP4056 会热，传感器腔与充电腔隔开；充电时温度读数会有偏差，属预期。
- **尺寸（已定稿）**：载板 80×60；18650 带簧片电池座 **78 × 22 × 21 mm**；PMS5003 50 × 38 × 21；打印件 bbox **94.8 × 77.8 × 50.39 mm**（base）、**94.8 × 72.8 × 22.4 mm**（lid）；base 55.89 cm³ ≈69.3 g + lid 25.83 cm³ ≈32.0 g，PLA 两件 ≈101.3 g。**PMS 转接板必须外置**，详见 9.2。

### 9.3 v2 内嵌 PMS（2026-12-03）

第二版把 PMS5003 收进盒内，文件 `weatherstation-box-v2.scad`，参数名与 v1 一致但值不同。核心思路：PMS 进出风面（50×21 长边面）朝底板平放，用底板开孔自吸自排；电池座放 PMS 上方贴背板点胶；载板仍挂盖板支柱。省去 PMS 外挂件与背板排线出线口，整机自洽。

**与 v1 的关键差异**：

| 项 | v1 | v2 |
|---|---|---|
| PMS5003 | 盒外外挂 | 盒内最底层，进出风朝底板 |
| `cav_d` | 68 | **72**（容纳 PMS）|
| `cav_h` | 48 | **47.5**（base 最小边 49.9<50 进免费档）|
| 电池座 | y 7…29 贴底板 | **y 42…64** 贴背板，留 4mm 走线缝 |
| TP4056 | 6mm 垫台 | 贴载板顶面 |
| `usbc_z` | ≈39.8 | **33.8**（凹槽深 1.2，底壁 1.2）|
| 传感器通风槽 | 9 条 | **5 条**（对齐 AHT20/BMP280 x 50–80）|
| 其余侧面/底面通风 | 一大堆 | 只保留 PMS 进出风 + 右壁 3 孔 + 盖板 5 槽 |

**布局**（内腔 90×72×47.5，立放盖板朝前，z 为出墙深度）：

| 件 | 位置（腔 x×y×z）| 固定 |
|---|---|---|
| PMS5003 50×38×21 | 20–70 × 0–38 × 0–21（进出风朝 -y 贴底板）| 点胶 |
| 电池座 78×22×21 | 5–83 × 42–64 × 0–21（贴背板）| 点胶 |
| 载板 80×60 | z 27–28.6，挂盖板 4 支柱 | 4×M2.5×6 自攻 |
| TP4056 | 载板前侧，Type-C 朝 -x | 固定到载板 |
| AHT20/BMP280 | 载板 x 50–80 / y 35–55 | 焊在载板 |

PMS 与电池之间留 **4mm 缝**（y 38–42），PMS 的 8P 接口（+y 面）排线经此缝上到载板；**GY1705A01 转接板焊到载板背面**（朝 PMS 面），不占正面净空、不加深盒子。

**通风**：底面 4×Ø2.5 进风 + Ø18 出风 + 隔离筋（PMS 自吸自排）；右侧壁 3×Ø4 进风 + 盖板 5 槽出风（AHT20/BMP280 自然对流）。

**尺寸与重量**：base-v2 59.05 cm³（94.8×81.8×49.89，PLA 73.2g / 树脂 67.9g）、lid-v2 29.77 cm³（94.8×76.8×21.90，PLA 36.9g / 树脂 34.2g），合计 88.82 cm³ / PLA 110.1g / 树脂 102.1g。base 最小边 49.9mm<50 且树脂 67.9g<90g，base 与 lid 各自符合嘉立创免费档。

### 9.1 外壳定稿（2026-11-14，2026-11-26 / 2026-12-02 修订）

模型：`hardware/enclosure/weatherstation-box.scad`（OpenSCAD 参数化，`part="base"|"lid"|"upright"|"section"|"all"`），
导出件：`base.stl`（94.8 × 77.8 × 50.39，55.89 cm³ ≈69.3 g PLA / 64.3 g 树脂）、`lid.stl`（94.8 × 72.8 × 22.4，25.83 cm³ ≈32.0 g PLA / 29.7 g 树脂）。

| 项 | 数值 |
|---|---|
| 内腔 | 90 × 68 × 48 mm（壁厚 2.4、底板 2.4、盖板 3.0、圆角 R6） |
| 外形 | 打印件 bbox：base 94.8 × 77.8 × 50.39 mm、lid 94.8 × 72.8 × 22.4 mm；三边 <100 mm。嘉立创免费档：lid 符合（最小边 22.4 <50 mm、约 30 g）；base 最小边 50.39 >50 mm，**不符合**，需 FDM 或付费。差 0.39 mm：`cav_h` 48→47.5（同时下移后壁 z=45 的 4 个 Ø4 出风孔）或 `floor_th` 2.4→1.9 即可，base 与 lid 分两单各打一个 |
| 载板位置 | 板面距底板内侧 27 mm；4 根 Φ6 支柱挂盖板下方，M2.5 自攻（底孔 Φ1.7、盖板通孔 Φ2.8）。2026-11-26 修正 `cav()` 多算 2.4 mm 的问题后，PCB 顶面到盖板 19.4 mm（扣唇边实际 18.2 mm）；板上最高件是 TPS61023 模块（实测安装高 ≈16 mm，含排针），余 2.2 mm |
| 电池仓 | 底部 y 7…29，容 78 × 22 × 21 的带簧片单节座；直接贴底板，**点胶固定** |
| 通风 | 盖板 9 条 3 × 32 竖槽（x 18.9…73.9）+ 顶面 4 × Φ4 + 左右壁各 4 条 3 × 26 + 底面 6 × Φ4（前仓） |
| 导光孔 | 盖板 2 × Φ3，正对 TP4056 模块的两颗 LED（a=3 / b=8 / c=1） |
| USB-C | 左壁 14×8×2.2 凹槽 + 10.5×4.5 通孔，中心高 **39.8**（从底板外表面起算；模块底面垫 6 mm） |
| PMS 出线 | 背板 **22 × 12** 口（立放后右上），8P 2.54 母头可穿过；排线从 J3 绕载板右缘出箱。转接板必须外置 |
| 摆放 | **立放**：盖板朝房间、电池贴背板、底面 4 个圆角支撑脚（着地 10×12、高 5 mm，四边往上收到 6×8、底角 R1.2，不外悬、不需支撑）做脚；插线在左下 |
| 打印 | base 背板贴床正放、lid 翻面（柱朝上），层高 0.2、壁厚 3 圈、填充 15–20%，**不需要支撑** |

装配顺序：拧盖板 4 颗 M2.5 → 掀开盖板（载板和传感器跟着走）→ 电池座贴底板、点热熔胶 → 装回盖板 → 插电池、盖好。

### 9.2 PMS 转接板与 TP4056 的机械约束（2026-11-26）

- **PMS 转接板必须外置**：GY1705A01（1.25T→2.54，8P 弯针）插在 J3 上实测安装高度 **≥26 mm**；盖板下净空 19.4 mm、扣 1.2 mm 唇边实际 **18.2 mm**，至少顶出 7.8 mm。即使对准 3 mm 宽通风槽，也会堵住风道并顶穿盖板。转接板留在盒外，J3 只插 **8P 2.54 母对公**排线；背板开口 **22×12 mm**。也可以去掉转接板，用 1.25T→2.54 公头线直接插 J3。
- **TP4056 固定**：模块底面垫到总高 **6 mm**（垫块约 4.9 mm + 1.1 mm VHB），两侧 UV 胶固定在载板前侧；USB-C 座心在 **39.8 mm**。只贴 1.1 mm 胶会让座心低约 4.9 mm，和开孔对不上。模块四个角是焊盘不是机械孔，不要直接拧螺丝。
- **载板支柱**：`lid()` 里的支柱不能用 `cav()`（会多加 `floor_th`，短 2.4 mm）；修正后 STL 的柱底在盖板平面下方 19.4 mm，PCB 顶面正好落在柱底。
- **电池座固定（2026-12-02）**：去掉原托板 + 左右挡 + 后挡（横贯内腔、中间悬空很脆，还挡住四角立柱），电池座直接贴底板点胶固定，底盒内腔保持干净。
- **USB-C 凹槽（2026-12-02）**：左壁凹槽深 2.2 → **1.4 mm**，槽底到内腔壁厚 0.2 → **1.0 mm**（原 0.2 太薄会断裂）。

---

## 10. PCB 设计流程（EasyEDA Pro / easyeda-agent）

用 `easyeda-agent` skill 操作嘉立创 EDA 专业版，按 skill 的验证流程执行：

1. `easyeda health` 确认内置浏览器、工程、文档可用；先做快照。
2. 在现有 `室内天气站` 工程上改，不改 BL0906 工程。
3. **原理图**：P1/P2 保持主体；新增 P3（PMS5003）—— **已完成 2026-11-13，见 10.1**：
   - U6 = **1×4P 排针**（TPS61023 模块 4 线外接：`VSYS`/`GND`/`5V_PMS`/`GPIO15`）、J3 = **1×8P 排母**（接 1.25T→2.54 转接板，只接 VCC/GND/TXD 三根）、输入 100 µF、输出 470 µF + 100 nF；**Q4/Q5 不画**（TPS61023 自带 En，关断由 GPIO15 直控）；
   - 网络（实际落网的 6 条）：`VSYS`、`5V_PMS`、`GND`、`GPIO15`、`GPIO12`（1k 串联后叫 `PMS_TX`）、`PMS_TX`；文档早前写的 `5V_IN` 已随 Q4 取消而不存在；
   - ~~P1 增加 J4/F2（第二电池）~~：**已取消**（2026-11-14 改单节），P1 保持只有 J1/F1；
   - 回读连接关系并让用户确认。
4. **PCB 布局**：先画板框 + 4×M2.5；放模块；保证 Type-C 出板边、ESP-12F 天线净空、PMS 8P 座在板边、升压环路小、AHT20 引线远离热源；按 skill 要求展示布局并**取得用户确认后再整板布线**。
5. 布线、铺铜、DRC；修复后连续两轮自检（含保存重载和新回读）。
6. 保存 → 重载 → 回读/渲染；导出 Gerber、BOM、坐标文件。
7. 交付原理图 PDF/图片、PCB 正反面、Gerber/BOM 和未覆盖项。

### 10.1 原理图完成状态（2026-11-13）

改动前的快照：`.easyeda/snapshots/indoor-weather-20261113-before-p3.epro2`（129 KB，zip 校验通过）。

页面：P1 `3057e3c78bd64f54`、P2 `d2f8d136c9611719`、**P3 `6e8019260573320a`（新增）**。

**P3（PMS 电源，仅主卧装配）** 器件：U6 1×4P、C12 100 µF 钽（输入）、C13 470 µF 电解 + C14 100 nF（输出）、R16 1k（D6 串联）、R17 10k（D6 下拉）、J3 1×8P。网表（逐 pin 回读）：

| 网络 | 成员 |
|---|---|
| `VSYS` | C12.1, U6.1 |
| `5V_PMS` | C13.1, C14.1, J3.1, U6.3 |
| `GND` | C12.2, C13.2, C14.2, J3.2, R17.2, U6.2 |
| `GPIO15` | U6.4（En） |
| `GPIO12` | R16.1, R17.1 |
| `PMS_TX` | R16.2, J3.5 |

J3 的 3/4/6/7/8 标了 NC 叉（备 SET/RXD/RST 测试点，不接）。

**P2 改动**：U4（AHT20）按实测脚序重接为 1=3V3 2=GND 3=SCL 4=SDA（原来 1/3/4 接错）；U5 由 4P 换成 **6P**（1=3V3 2=GND 3=SCL 4=SDA 5=CSB 6=SDO）；新增 R18（CSB→3V3）、R19（SDO→GND）两个 0 Ω 跳线位并标 **不进 BOM（默认空贴）**；删除 H1（BME280 并入 U5）与 C11。

P2 网表：`3V3{C10.1,C5.1,J2.4,R18.2,U4.1,U5.1}`、`GND{C10.2,C5.2,C7.2,J2.3,Q3.2,R11.2,R15.2,R19.2,U4.2,U5.2}`、`CSB{R18.1,U5.5}`、`SDO{R19.1,U5.6}`、`SCL{U4.3,U5.3}`、`SDA{U4.4,U5.4}`、`GPIO14{C7.1,R10.2,R11.1}`、`USB_5V{C9.1,R10.1}`、`WAKE_B{Q3.1,R14.2,R15.1}`、`WAKE_C{C9.2,R14.1}`、`RST{J2.6,Q3.3}`、`TX{J2.1}`、`RX{J2.2}`、`GPIO0{J2.5}`。

校验结果：`sch check` P1/P2 **0 电气错误**（0 浮空引脚、0 悬挂线、0 多网线、0 几何-网络不一致），`bridge-check` 0 桥接/0 孤儿；剩余 11 条是观感项（marker 重叠、旗反向、文字重叠、已证无接点交叉）。P3 剩 1 条 `missing-partition`（P3 无功能分区框）——分区/虚拟组的存储目录 `~/.easyeda-agent/workflow/` 在当前沙箱只读，改不了，只影响图纸观感，不影响网表与 PCB。

已知待办：P3 分区框（需用户在 GUI 补画或给沙箱写权限）；`sch destagger --apply` 曾把 U4 的 SCL/SDA 弄丢（脚本自己报「对账不过」），已手工补回并复核，之后不要再对 P2 跑 `--apply`。

### 10.2 PCB 完成状态（2026-11-16 定稿）

工程：`室内天气站`，PCB 文档 `9419c49d92faf3fd`（PCB1），绑定 Schematic1 `8cb1910d82685183`。

- 板框 **80 × 60 mm、R3**，4 × Φ2.7 安装孔（距边 3.4 mm）；器件 **48 个 + 3 个 Mark 点**，全部在正面；
- **布线完成**：**216 段**（顶层 157 / 底层 59）、**40 个过孔**、总长 **938 mm**；线宽 1.02 mm ×29（电池/充电/VSYS/USB）、0.63 mm ×30（3V3/5V_PMS）、0.25 mm ×157（信号，`OUT+` 例外，见下）；
- **`pcb drc` passed = true**（0 违规）；`pcb check` **ERROR=0 / WARN=14**；
- 剩余 14 条全部为可接受项：
  - `decap-too-far` 6 —— C2/C12 是 100 µF 钽、C3/C13 是 470 µF 电解，主要承担储能；C1 是 10 µF 0805 MLCC，U3 输入的高频去耦由 C4（距 U3.3 **2.45 mm**）承担，C14（距 U6.3 **3.05 mm**）承担 U6 输出；C5 2.9 / C10 2.8 mm 喂的是 AHT20/BMP280 的 µA 级电流，且两颗地焊盘都在连续 GND 铺铜内。现有封装下 3.7/3.9 mm 已是物理极限（C1 往右 0.74 mm 顶到 U3 本体、C12 往左 0.68 mm 进 U6 排针 courtyard）；
  - `parallel-coupling` 5 —— BAT+/BAT− 是同一束直流；RX/TX 只有 9600 波特；SCL/SDA 只有 100 kHz，3W 规则不适用；
  - `power-not-poured` 2 —— 3V3 / VSYS 未铺铜，两层板已被 GND 占满，再铺会与地抢缝；
  - `acute-angle` 1 —— (44.96, 22.99) 是 45° 斜切拐角，内角实际 135°，工具判据误报；
- **禁布区**：模块位（x 0…29.3 / y 8…25.5，no-components）、天线 no-pours（x 69.6…80 / y 3.8…16.5）、ESP flash 禁铺（x 47.6…50 / y 6.2…17.5，U1 底部 6 个测试盘下方）、天线 no-wires（x 65.3…73.4 / y 3.4…20.1）；
- **3V3 绕天线问题已修复（2026-11-15，由用户改线）**：原底层沿板右缘绕行、距 ESP-12F 模块边缘仅 1.03 mm、且 12.7 mm 落在天线 no-pours 区内的 0.25 mm 干线已删除。现 3V3 自 J2.4 沿 y=22.99 进 x=44.96 竖线，再经 y=36.7 走到 x=72.5 后上到 y=42.2 供给 U5/R18/C10 —— 天线禁布区内**任何网络 0 段走线**；
- **丝印**：14 条自由文本（顶 7 + 底 7 镜像：`BAT`/`UART`/`PMS5003`/`TP4056`/`AHT20`/`BMP280`/`5V BOOST`）+ J2/U2 引脚名（`3V3`/`GND`/`TX`/`RX`、`IN+`/`IN−`/`BAT+`/`BAT−`/`OUT+`/`OUT−`）+ `RESET`/`BOOT`；已核对 0 压盘、0 压孔、正反面各自 0 重叠，位号全部转正（silkFlipped 0）；
- **`OUT+` 线宽复核（2026-11-21，已打板，不重打）**：`OUT+` 全网 10 段均为 **0.25 mm**，但要拆开看：
  - `U2.5(OUT+) → Q1.3` 功率段约 **7.1 mm**，只承载电池放电电流（ESP 发射峰值约 0.3 A + PMS 升压输入约 0.2 A + 传感器，合计约 0.5–0.6 A）；0.25 mm/1 oz 外层按 IPC-2221 约 **0.9 A @ 10 °C** 温升，该段电阻约 14 mΩ，0.6 A 时压降约 8 mV、功耗约 5 mW，Q1 自身 `Rds(on)` 压降（25–30 mV）更大；
  - `Q1.3 → R12.1` 的 **43 mm** 长段是 A0 电池电压采样支路，电流仅 `4.2 V / 570 kΩ ≈ 7.4 µA`，不是功率路径；
  - **1 A 充电电流不经过 OUT+→Q1**：插 USB 时 Q1 关断，充电走 `BAT_RAW → F1 → BAT+ → U2.3`，这几条均为 **1.0 mm**；
  - 结论：本版可用，**不重新打板**；下一版把 `OUT+` 归入 0.63/1.0 mm 电源类即可，与其他修订一起做。
- **`USB_5V` 分支线宽复核（2026-11-21）**：主功率段 `U2.1 → D1.2` 为 **1.0 mm**（6 段，约 8.4 mm），插 USB 时承载系统负载（ESP 峰值约 0.3 A + PMS 升压输入约 0.2 A）；`R9/Q2` 分支与 33 mm 的 USB 检测/唤醒分支为 **0.25 mm**，稳态电流 <1 mA（R9 约 50 µA + Q2 基极约 0.43 mA + R10/R11 约 18 µA），0.25 mm/1 oz 外层约 0.9 A @ 10 °C，**无需加粗**。
- **`R9` 取值（2026-11-21 定）**：原理图/PCB BOM 中 R9 为 **100k**（C149504），与 §6.1/§6.4 写的“10k 泄放”不一致。**本版按 10k 装配**（0805，和 R1–R6 同料）：
  - R9 决定拔 USB 后 `USB_5V` 的放电速度，进而决定 Q2 关断、Q1 导通的切换时间；按 TP4056 模块输入约 10 µF 估算，`USB_5V` 从 5 V 放到约 3.6 V（Q1 开始导通）时，R9=10k 约 **18 ms**，R9=100k 约 **35 ms**。Q2 的 E-B 经 R6=10k 本身也提供约 10k 泄放，R9=10k 时有效泄放约 5k。若 Q2 改用 AO3401A P-MOS，则没有 E-B 基极电流，R9=10k 时有效泄放约 10k，切换时间约 **32 ms**；建议 R9 改 4.7k（约 16 ms）或 1k（约 4 ms）。
  - 10k 只在插 USB 时多耗约 0.5 mA，不影响电池续航；若 10k 实测拔 USB 仍复位，再降到 4.7k（约 11 ms）/1k（约 3 ms）。
  - 下一版在 LCEDA 里把 R9 的原理图值与 BOM 改成 10k；本版不改 PCB 快照，按 10k 装。
- **手头电容耐压复核（2026-11-22）**：本版按 **C2/C12 10 V、C3/C13 16 V、C1 25 V** 装配，全部可用：
  - C2/C12 钽：VSYS 最高约 5 V（USB 5.25 V 减 SS34 压降），10 V 使用率 ≤50%，满足钽电容 50% 降额；6.3 V 才是不能用的那档。
  - C3/C13 铝电解：3.3 V / 5 V 轨上 16 V 使用率 21% / 31%，余量充足；φ8 脚距 9.1/9.3 mm 都在焊盘范围内，注意实物是 φ8 而不是 φ10。
  - C1 MLCC：实装 FH `0805X106K250NT` = 10 µF 25 V **X5R** 0805（LCSC C40894）；VSYS 5 V 对 25 V 使用率 20%，足够。5 V 偏压下有效容量约剩一半，C2 100 µF + C4 100 nF 兜底。
- **Q2/Q3 极性（2026-11-22）**：Q2 是 **MMBT3906 PNP**（SOT-23，LCSC C2931711），Q3 是 **MMBT3904 NPN**（C20526）。Q2 不能用 MMBT3904 代换：Q2 的 E 接 `USB_5V`、B 经 R6 10k 到 GND、C 接 Q1 栅极；装 NPN 后 E-B 反偏、Q2 永远关断，Q1 栅极被 100k 拉到 GND，插 USB 时 Q1 仍导通，VSYS 会倒灌电池。每板补 1 颗 MMBT3906；S8550/BC807 等标准 SOT-23 PNP 也可，但先核对 1=B/2=E/3=C。手头若有富余 **AO3401A**（SOT-23，1=G/2=S/3=D），也可装在 Q2 位：G→R6/GND、S→`USB_5V`、D→Q1 栅极，功能相同（P-MOS 高边开关），但 P-MOS 没有 E-B 基极电流，R9=10k 时 USB_5V 放电比 PNP 慢约一倍（到 3.6 V 约 32 ms vs 18 ms）；建议 R9 用 4.7k（约 16 ms），或实测 10k 拔 USB 不复位再保留。3 台板共需 3 颗 Q2，别占用 Q1 的料。
- 尚未导出：Gerber、BOM、贴片坐标。

---

## 11. 实施顺序

1. 买/确认模块并逐项测量：TP4056 模块（先定单排 6 焊盘还是直贴）、AHT20×2、5V 升压、PMS 8P 线、18650×4、电池盒、外壳；记录尺寸、引脚、连接器方向——见 7.1.1。
2. 写并编译三份固件配置（与 PCB 并行）；先 `esphome config` 再 `compile`。
3. EasyEDA 原理图 P1/P2/P3 → 用户确认 → PCB 布局 → 用户确认 → 布线/DRC → 导出。
4. 打板、焊接；先不接电芯，用限流电源测 3V3/Vsys/5V_PMS/充电/切换。
5. 先做一台气候站（书房或客厅）验证深睡、I2C、API；再做主卧（PMS）；最后客厅。
6. 接保护后的电芯，测充电电流、充满截止、拔 USB 无倒灌、深睡电流、PMS 完全断电。
7. UART 首次烧录（GPIO0 拉低）；之后 USB 在线时 OTA。
8. 新配置只对改造后的板子有效；旧 NodeMCU 上 A0/GPIO14 是悬空/板载分压，不要直接烧新配置验证。
9. 验证完成后退役旧 `weatherstation_*` 设备，按需把新设备名改回原名称。

---

## 12. 验证清单

1. **上电前**：万用表测 B+/OUT+/Vsys/3V3/5V_PMS/GND 无短路；确认电池极性；确认 TP4056 模块确有 DW01+8205；逐根核对 4P/6P/8P 线序，**VDD/GND 绝不能接反**。
2. **电源**：限流 100 mA 上电，3V3 稳定 3.3 V；插 USB 时 Vsys≈4.5–4.6 V，拔掉后≈电池电压。
3. **切换**：插 USB 时 AO3401 栅极≈5 V、电池只充电；拔掉后栅极≈0 V、P-MOS 导通、无倒灌；示波器看插拔瞬间 3V3/RST 无复位。
4. **充电/保护**：三台均约 1 A（主卧 0.5 A/节）；充满后 TP4056 截止，设备继续由 USB 供电；PTC 和 DW01 正常；**第一次充电有人值守**。
5. **电池装配**：装/拔电池盒后能正常上电；深睡电流仍在 35–50 µA；1 A 充电 30 min 后摸 TP4056 模块温度。
6. **静态电流**：拔 USB 测电芯端，深睡 **35–50 µA**；>200 µA 查 USB 分压、GPIO 上下拉、TP4056 漏电、传感器模块板载 LDO、升压模块。
7. **PMS 断电**：GPIO15 低/深睡时 5V_PMS≈0 V；PMS 断电时测不到回灌电流；GPIO15 上电默认低，PMS 不会在启动时转。
8. **I2C 与地址**：上电后（ESP 不驱动总线时）量 SCL/SDA 空闲电平约 3.3 V，确认模块自带 4.7 k 上拉；`scan: true` 时看到 **0x38（AHT20）和 0x76（BMP280）**，或客厅只有 **0x76（BME280）**；日志无 I2C 错误；BMP280 若是 0x77 就改配置。
9. **读数**：AHT20 温度/湿度与参考表对比；BMP280/BME280 气压与本地气象站对比；HA 只应出现一个 `Temperature`；用温枪/手摸确认板热不影响读数。
10. **ADC/USB 检测**：万用表对比 `Battery Voltage`（3.6/3.9/4.1 V）；GPIO14 插 USB≈3.2 V、拔掉≈0 V；低电分支在 3.50 V 以下进入 30 分钟睡眠。
11. **PMS 数据**：上电 30 s 后 PM1.0/2.5/10 有值；与旧 zhuwo 站或参考仪器对比；检查校验错误和丢帧；预热阶段不应把垃圾值发到 HA。
12. **夜间停**：23:00–07:00 的 PMS 唤醒日志显示跳过，气候仍发布；07:00 后恢复；SNTP 失败时按非夜间处理。
13. **唤醒/HA/OTA**：USB 供电时看日志：采样 → WiFi → API → `Beginning sleep`；10 min 后再次唤醒；HA 实体正常；USB 在线时 OTA。
14. **外壳**：PMS 风扇能自由进出风；充电热不进入传感器腔；天线不被电池/金属遮挡；USB-C 可插；按钮可操作。

---

## 13. 风险与注意事项

- **电池装配**：单节也要 PTC、电池座固定、引线 strain relief；第一次充电有人值守。
- **PMS 5V 升压静态电流**：靠 TPS61023 的 En 关断，到货先量 En=0 时的输入电流（目标 <5 µA）；若不达标就补 AO3401 断输入（廉价 MT3608 空载可到 mA 级，3000 mAh ÷ 1 mA ≈ 125 天，会把 110–180 天拉到约 65 天）。
- **GPIO15 boot strap**：必须保持 10k 下拉；NPN 基极电路不要在上电时把 GPIO15 拉高；布局前确认。
- **GPIO12 boot strap**：PMS TX 经 1k 接 GPIO12，必须有 10k 下拉；PMS 在启动阶段断电，进一步保证安全。
- **PMS 预热与噪声**：30 s 预热是能耗大头；60 min + 夜间停是卧室折中；对噪声敏感可改 2 h 或只在白天采样。
- **夜间停依赖 SNTP**：每次唤醒重新同步，最多等 5 s；同步失败按非夜间处理；不想要就删掉 `time` 块。
- **TP4056 发热**：1 A 充电在密闭壳里会热，可能触发热调节降流；主卧充电腔与传感器腔隔开，必要时降 500 mA。
- **电芯统一 18650**：三台电池仓、充电参数、BOM 只需一种电芯；同一台内不要混用不同容量/新旧电芯。
- **纯 API 丢数据**：HA 10 s 内没连上，本次数据会丢；深睡时 HA 显示不可用，属预期。
- **I2C 地址/重复温度实体**：AHT20 0x38、BMP280/BME280 0x76，不冲突；BMP280 温度必须 `internal: true`。
- **4P/6P/8P 线序**：不同批次颜色可能不同，必须按丝印 + 万用表确认；VDD/GND 反接会烧模块。
- **AHT20/BME280 热隔离**：靠近 TP4056/升压/PMS 会测高温度、湿度偏低；必须放在独立通风腔。
- **ESP-12F 贴焊与返修**：裸模块直接回流，焊盘做错/模块损坏难以单独更换；布局前确认焊盘几何，天线端外伸。
- **天线净空**：ESP-12F 天线下方铺铜会掉 WiFi；升压电感和 PMS 风扇线远离天线。
- **裸电芯**：TP4056 保护板 + PTC 是唯一保护；第一次充电有人值守；电池盒固定、引线加 strain relief。
- **共用外壳**：三台完全同壳（打印件 bbox base 94.8 × 77.8 × 50.39 mm）；PMS 出线口 **22×12**（客厅/主卧打开，书房用胶塞封住）；PMS 及 GY1705A01 转接板都在盒外，风道不进箱。
- **纯 API 与 Domoticz 迁移**：新固件沿用旧设备名/传感器名，但 HA 按 MAC 识别，换板后仍是新设备条目；必须先断电拆旧设备、在 HA 删除旧条目，再上电发现新板，否则会出现同名两台设备并抢 mDNS。

---

## 14. 参考

- TP4056 负载共享/电源路径原理与开源小板：
  - <https://github.com/DoImant/TP4056-Power-Path-PCB>
  - <https://github.com/wagiminator/Power-Boards/tree/master/LiPo_Charger_LS_TP4056>
  - <https://www.yy-ic.com/blog/can-tp4056-charge-a-battery-while-powering-the-load-load-sharing-and-power-path-explained>
- ESPHome 组件文档：
  - deep_sleep: <https://esphome.io/components/deep_sleep/>
  - ADC: <https://esphome.io/components/sensor/adc/>
  - AHT10/AHT20: <https://esphome.io/components/sensor/aht10/>
  - BMP280: <https://esphome.io/components/sensor/bmp280/>
  - BME280: <https://esphome.io/components/sensor/bme280/>
  - PMSx003: <https://esphome.io/components/sensor/pmsx003/>
  - time/SNTP: <https://esphome.io/components/time/sntp/>
  - API: <https://esphome.io/components/api/>
- PMS5003 数据手册（Plantower）：5 V、工作电流 ≤100 mA、待机 ≤200 µA、UART 9600、上电约 30 s 稳定。
- 独立 PMS 电池站的旧方案已删除，需要时查 git 历史。
