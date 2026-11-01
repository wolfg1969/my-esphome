# 天气站锂电改造设计（18650 / 14500 + 整合载板）

> 状态：**设计文档，未实施**。  
> 当前仓库里的 `weatherstation_livingroom.yaml` 保持原样（NodeMCU + BME280 + MQTT/Domoticz）。  
> 本文中的固件 YAML、模块清单和 PCB 方案是待实施方案，尚未写入工程、尚未编译、尚未打板。

---

## 1. 背景与目标

`weatherstation_livingroom` 现在是 NodeMCU（ESP8266）USB 供电 + BME280，每 60 s 通过 MQTT 向 Domoticz（idx 95）发布温湿压。改造目标：

- 单节 **18650 或 14500** 锂离子电池供电，支持 USB-C 充电；
- **边充边用**，USB 插入时保持在线（方便 HA、OTA）；
- 电池模式 **5 分钟上报一次**，其余时间深度睡眠；
- **不再使用 Domoticz**，改为 ESPHome 原生 API，由 Home Assistant 直接接收；
- 传感器改用 **AHT20+BMP280 二合一 4 脚 I2C 模块**（温湿度 0x38、气压 0x76，VDD 2.0–5 V，附 20.5 cm 4P 线），比单只 BME280 便宜；
- 电池为**裸电芯，没有保护板**，必须外加硬件保护；
- **全部采用现成模块**，设计一块整合载板 PCB，模块直接焊接，电池通过外接引线连接。

关键约束：

- ESP8266 持续开 WiFi 约 70–80 mA，3000 mAh 也只能撑 1–2 天，必须深度睡眠。
- NodeMCU 的 USB 串口芯片 + AMS1117 静态电流大。改用**裸 ESP-12F 模块**（无板载 LDO/串口芯片）后这一项自动满足，3V3 一律由载板 HT7833 提供。
- ESP8266 定时深睡必须把 **GPIO16 经 470 Ω 接到 RST**。
- ESP8266 的 ADC 固定 0–1 V，ESPHome 的 `attenuation` 只支持 ESP32，ESP8266 配置里不能写。
- AHT20 首次读取在 `component.update` 后约 80 ms（驱动繁忙时会重试），BMP280 16x 温压约 76 ms（113 ms 是 BME280 含湿度的三通道值）；唤醒后必须对两个传感器显式 `component.update`。

---

## 2. 总体方案

```
USB-C 5V ── TP4056 充电/保护模块 ── 18650/14500 裸电芯（经 PTC）
                 │
                 ├── SS34 ── Vsys ── HT7833 ── 3V3 ── ESP-12F + AHT20/BMP280 模块
                 │             ▲
                 │             │
                 │        AO3401（负载共享 P-MOS）
                 │             ▲
                 │        2N3906（栅极驱动）
                 │
                 └── 电池电压分压 → A0
                 └── USB 检测分压 → GPIO14
```

- USB 插入：负载由 USB 经 SS34 供电，电池只走 TP4056 充电，充电器能正常判满/截止。
- USB 拔出：AO3401 导通，电池经低 Rds(on) 给 Vsys 供电；切换瞬间由体二极管兜底。
- Vsys 经 HT7833 降到 3.3 V，供 ESP-12F 和 AHT20+BMP280 模块。
- ESP-12F 深睡 5 分钟，醒来采样 AHT20/BMP280 和电池，连 WiFi/API，发布后睡回去。
- USB 插入时通过 GPIO14 检测到 VBUS，`deep_sleep.prevent`，设备保持在线。

---

## 3. 模块与物料清单

| 模块/器件 | 建议规格 | 数量 | 说明 |
|---|---|---|---|
| ESP-12F 裸模块 | 安信可 AI-Thinker ESP-12F，24×16 mm，22 个半孔焊盘（2.0 mm 间距），无板载 LDO/串口芯片 | 1 | 直接贴焊在载板上；3V3 由载板 HT7833 供；天线一端必须做净空 |
| AHT20+BMP280 二合一模块 | 16×16 mm，4 脚 I2C（丝印 SCL/GND/SDA/VDD），VDD 2.0–5 V，φ2 mm 安装孔、孔距 12 mm，附 20.5 cm 4P 线 | 1 | 温度/湿度来自 AHT20（0x38），气压来自 BMP280（0x76/0x77）；资料标称工作 23 µA、休眠 0.25 µA；载板用同规格 4P 座或焊 4 个焊盘 |
| TP4056 Type-C 充电保护模块 | DW01A + 8205A，5 V/1 A，IN±/B±/OUT± 六焊盘 | 1 | **这块就是电池保护板**，裸电芯只接它 |
| HT7833-A-EV LDO **芯片** | SOT-89-3，3.3 V / 500 mA，静态 4 µA | 1 | **不是带排针的模块**，直接贴片在载板上（U3）；IN 侧 10 µF、OUT 侧 470 µF；TAB 是散热面，覆铜面积按手册留。引脚顺序以规格书/U3 实测为准（见 6.1.1） |
| 电池盒 | 18650 或 14500，外接引线 | 1 | 裸电芯；换电池只换电池盒，载板不动 |
| PTC 自恢复保险丝 | **1812L200/8GR**（LCSC C18198338），1812 封装，I_hold 2 A / I_trip 4 A / 8 V / 初始阻值 20 mΩ | 1 | 串在电池座与 TP4056 B+ 之间（F1）；4 A 跳闸高于 DW01A 的过流点，正常不动作，作第二级保护 |
| AO3401 | SOT-23 P-MOS | 1 | 负载共享 |
| 2N3906 | SOT-23/TO-92 PNP | 1 | 栅极驱动，保证 USB 时关断 |
| SS34 | SMA 肖特基 | 1 | USB 5V → Vsys |
| 2N3904 + 100 nF + 10k + 100k | 可选 USB 插入唤醒 | 1 组 | 不加则深睡中插 USB 最多 5 分钟才上线 |
| 电阻 | 10k×4、100k×3、470k、180k、470 Ω | | 见第 5 节 |
| 电容 | 100 nF×8（0805 X7R 50 V）、10 µF×1、100 µF×1、470 µF×1 | | 10 µF：0805 X5R；100 µF：**CASE-C 6032 钽电容 ≥10 V**（见下）；470 µF：φ8 贴片铝电解，靠近 ESP-12F |
| 编程排针 | 1×6 2.54 mm（TX/RX/GND/3V3/GPIO0/RST） | 1 | 首次 UART 烧录 |
| 电池连接器 | JST-PH 2P 或焊盘 | 1 | 防反插，丝印标极性 |
| 按键 | RST / GPIO0 贴片轻触开关 | 2 | 裸模块没有按键，必须外挂 |
| 电源开关 | 可选 | 1 | 串在 OUT+ 到负载 |
| M2.5 铜柱/螺丝 | 4 | | 安装孔 |
| USB 5V/2A 充电头 | 1 | | 500 mA 充电 + WiFi 峰值 |

说明：AHT20 + BMP280 二合一模块通常比一只 GY-BME280 便宜；模块自带 4P 端子线，载板可放对应 4P 座，或直接焊模块背面的 SCL/GND/SDA/VDD 焊盘。线序以模块丝印和万用表实测为准（见第 11 节）。原理图目前按 **AHT20、BMP280 各自独立的 4 脚模块** 留座（U4/U5），并另留 BME280 六脚位 H1；若最后买到的是二合一模块，只需接到 U4 或 U5，封装和网络都不用改。

电容材质与耐压（原理图现有选型）：

- **C1 = 10 µF** 是 **0805 X5R 陶瓷电容（MLCC）**，不是电解；耐压 50 V，余量充足。
- **C2 = 100 µF** 是 **CASE-C 6032 钽电容**，接在 VSYS 上。USB 插入时 VSYS 最高约 4.6 V，6.3 V 耐压只剩约 27% 余量，低于钽电容常用的 ≤50% 降额；下单时换成 **10 V 或 16 V** 同容值。
- **C3 = 470 µF** 是 **φ8 贴片铝电解**（脚距 9.3 mm），不是直插件；高度决定整板厚度。
- 100 nF 全部为 0805 X7R 50 V。

---

## 4. 电池兼容性（18650 / 14500）

两者都是 3.7 V 锂离子（满 4.2 V、空 3.0 V），**充电、保护、采样、固件完全通用**；因为电池是外接引线，换电池只需换电池盒和 JST-PH 插头。

- **14500 必须是 3.7 V 锂离子（LiCoO2/NMC）**。**不能用 LiFePO4 14500**（标称 3.2 V、满 3.6 V），TP4056 的 4.2 V 会过充。
- 充电电流：18650 用 500 mA；14500 容量小（通常 600–1000 mAh），建议 **300–500 mA**。TP4056 模块默认 1 A，需要把 RPROG 从 1.2k 改成 **2.4k（500 mA）**；若 14500 小于 800 mAh，改 **4k（300 mA）**。
- 14500 内阻比 18650 高，WiFi 发射时电压跌落更明显；固件在 WiFi 连接前先采样电池，百分比按空载附近读数计算，仍然只能算粗略值。
- 低电截止、过放/过充保护、3.3 V LDO 都不变；TP4056 模块的 DW01 对两种电芯都适用。
- 续航差异很大：14500 约 600–1000 mAh，5 分钟上报只能撑 **1.5–3 周**；如果主要用 14500，建议把上报改成 10–15 分钟。

按每次唤醒 6–10 s、平均 80 mA、深睡 35–50 µA 估算，约 **40–65 mAh/天**：

| 电芯 | 容量 | 5 分钟上报 | 10 分钟上报 |
|---|---|---|---|
| 18650 | 3000 mAh | 45–70 天 | 90–140 天 |
| 14500 | 800 mAh | 12–19 天 | 24–38 天 |

---

## 5. 载板电路

### 5.1 电源路径

```
USB-C 5V (TP4056 IN+) ──┬── SS34 ── Vsys ── HT7833 ── 3V3 ── ESP-12F + AHT20/BMP280 模块
                        │             ▲
                        │             │ S
                        │             └─ AO3401 (D=OUT+, G, S=Vsys)
                        │                       │
                        │                       └─ Q2 2N3906 集电极 (E=IN+, B=10k→GND)
                        │                                  │
                        │                                100k
                        │                                  │
                        │                                 GND
                        └── 10k 泄放 ── GND

18650/14500 + ── PTC ── TP4056 B+          TP4056 OUT+ ── AO3401 D
电池 - ───────────────── TP4056 B-          TP4056 OUT- ── GND（系统地）
```

- TP4056 模块必须是**带 DW01A + 两个 8205A 保护**的版本；它是裸电芯的唯一保护。
- 电池 **+** 经 PTC（F1，2 A/8 V 1812）接 TP4056 B+，电池 **-** 直接接 B-；负载接 OUT+/OUT-；系统 GND = OUT-。
- SS34 从 USB 5V 到 Vsys；AO3401 的源极接 Vsys、漏极接 OUT+、体二极管方向为 OUT+ → Vsys。
- 2N3906 发射极接 USB 5V，基极经 10k 到 GND，集电极接 AO3401 栅极；栅极再经 100k 到 GND。
  - USB 插入：PNP 导通，栅极被拉到约 5 V，Vgs 为正，AO3401 可靠关断。
  - USB 拔出：PNP 关断，100k 把栅极拉到 GND，AO3401 导通。
  - USB 5V 上的 10k 泄放让 PNP 发射极和栅极快速掉电，保证切换干脆。
- 只用 10k/100k 分压驱动栅极时，Vgs 接近 0，热态可能微导通，不要省掉 PNP。

### 5.2 采样与检测

| 功能 | 接法 |
|---|---|
| 电池电压 | OUT+ → 470k → A0（TOUT）→ 100k → GND；A0 对 GND 加 100 nF；4.2 V → 0.737 V |
| USB 检测 | USB 5V → 100k → GPIO14 → 180k → GND；5 V 时约 3.2 V，悬空时被 180k 拉低；GPIO14 加 100 nF |
| 深睡唤醒 | GPIO16 → 470 Ω → RST |
| I2C | GPIO5 = SDA（D1）、GPIO4 = SCL（D2）→ 二合一模块 4P 接口（丝印 SCL/GND/SDA/VDD）；模块自带 I2C 上拉，载板不再加；4P 线约 20 cm，100 kHz 下可用；插线前用万用表核对 VDD/GND，线色不可信 |
| 可选 USB 插入唤醒 | USB 5V → 100 nF → 10k → 2N3904 基极；基极 100k → GND；发射极 GND；集电极 → RST。插入时产生复位脉冲，设备立刻启动并检测到 USB |

**GPIO14 不要开内部下拉**，否则 100k/180k 分压的高电平会被拉到输入阈值以下。

### 5.3 ESP-12F 支持电路

- EN/CH_PD → 10k → 3V3
- GPIO15 → 10k → GND
- GPIO0 → 10k → 3V3，按键到 GND（烧录）
- GPIO2 → 10k → 3V3
- RST → 10k → 3V3；RST → 100 nF → GND；复位按键到 GND
- GPIO16 → 470 Ω → RST
- 3V3 由 HT7833 提供；裸 ESP-12F 模块自身没有 LDO 和串口芯片，深睡电流天然是芯片级的，不需要任何拆除。
- 裸模块没有复位/烧录按键，RST 与 GPIO0 各外挂一只轻触开关；也没有 USB 转串口，首次烧录走 UART 排针。
- 烧录排针：TX / RX / GND / 3V3 / GPIO0 / RST。
- ⚠️ 用 USB 给板子供电时，不要同时把串口适配器的 3.3 V 接到板上 3V3，会倒灌。

### 5.4 网络表（建议）

| 网络 | 连接 |
|---|---|
| `USB_5V` | TP4056 IN+、SS34 阳极、2N3906 E、USB 检测 100k、10k 泄放、可选唤醒 100 nF |
| `VSYS` | SS34 阴极、AO3401 S、HT7833 IN、10 µF + 100 µF |
| `3V3` | HT7833 OUT、ESP-12F 3V3、AHT20/BMP280 模块 VDD、470 µF + 100 nF |
| `BAT+` | 电池连接器 + → PTC → TP4056 B+ |
| `BAT-` | 电池连接器 - → TP4056 B- |
| `OUT+` | TP4056 OUT+、AO3401 D、470k 分压上端 |
| `GND` | TP4056 IN-/OUT-、所有模块 GND |
| `A0` | 470k/100k 中点 → ESP-12F TOUT |
| `GPIO14` | 100k/180k 中点 |
| `RST` | 10k 上拉、100 nF、按键、GPIO16（经 470 Ω）、可选 2N3904 C |
| `SDA/SCL` | GPIO5 / GPIO4 → 模块 4P 接口的 SDA/SCL（模块自带 4.7–10 kΩ 上拉） |
| `TX/RX` | GPIO1 / GPIO3 → 编程排针 |

二合一模块通过 4P 座或 4 个焊盘接到载板：3V3→VDD、GND→GND、SDA/SCL 按模块丝印；模块自带 I2C 上拉，载板不再加。优先用附带的 20 cm 4P 线，把模块放到壳体通风/远离热源的位置，线在壳内盘好并加 strain relief；若追求最短走线，也可直接焊模块背面 4 个焊盘。模块 VDD 旁放 100 nF。若实测深睡电流偏高且确认来自模块板载 LDO，可用一个 GPIO 控制 P-MOS 断电，但固件必须在测量前重新上电并等待 AHT20 初始化；默认方案不建议加。

---

## 6. PCB 设计约束

- 2 层、1.6 mm FR4、1 oz 铜，嘉立创常规工艺；目标尺寸约 **65×50 mm**（按实测模块调整），4× M2.5 安装孔。
- **ESP-12F 天线净空**：裸模块直接贴焊在载板上，天线端外伸到板边之外，天线正下方与两侧 15 mm 内**不铺铜、不走线**（含 GND 铜皮）；模块底下可留大面积 GND 作屏蔽，但要止于天线根部之前。若机械上无法外伸，就在天线下方开槽。
- **AHT20/BMP280 模块热隔离与通风**：模块经 4P 线接到载板的 U4/U5，放在壳体进风口的通风区（外壳开百叶窗/透气膜，板下可开长槽），远离 TP4056/DW01A、HT7833、ESP-12F 天线和充电大电流路径；线要固定、避免与天线平行。AHT20 湿度需要空气流通，不能完全密封。
- **传感器接口**：模块不上板，板上只放 U4/U5 的 1×4P 2.54 直插排针，留出插拔和盘线空间；排针加插头高度约 5 mm，外壳要留余量。模块自身的 16×16 mm 外形、φ2 孔只影响壳体固定，不影响载板板框。
- **USB-C 在板边**：U2（TP4056 接口弯排针）放在板边，使插在其上的 TP4056 模块 Type-C 座伸出板边、插线不受阻；若改用短线连接，则 Type-C 位置由壳体开孔反推。模块 LED 要可见。
- 大电流路径：电池/充电 1 A 走 ≥1.0 mm 或铺铜；5 V/Vsys ≥0.6 mm；3V3 ≥0.6 mm。
- 功率地与信号地单点汇合；A0/USB 检测分压靠近 ESP-12F，远离充电大电流环路。
- 丝印标出模块引脚、电池极性、3V3/GND、警告；测试点留焊盘。

### 6.1 画板前置清单（开工门槛）

每一项都直接绑定某个封装或板框尺寸，缺一项就可能整板报废。

> **以原理图为准**：载板实际对应 `hardware/室内天气站/` 的 P1 + P2。除 ESP-12F 裸模块直接贴焊外，其余模块都经 2.54 mm 排针/端子接入，所以要量的是**排针位置**、**ESP-12F 焊盘与天线朝向**和**引出线怎么走**，不是模块的安装孔。本节与第 3、5 节的文字描述冲突时，按原理图执行。

#### 6.1.1 器件与实物尺寸（必须实测）

| 位号 | 原理图器件 | 封装 | 原理图当前引脚 | 必须实测/确认 |
|---|---|---|---|---|
| U2 | 1×6 弯排针 2.54（TP4056 接口） | HDR-TH_6P-P2.54-V-M-2 | 1=USB_5V, 2=GND, 3=BAT+, 4=BAT-, 5=OUT+, 6=GND | 6 个网络是否与 TP4056 模块丝印同序；弯针朝板内还是板外；Type-C 座朝向与离板高度 |
| U3 | HT7833-A-EV（**芯片，不是模块**） | SOT-89-3 | 1=GND, 2=VSYS(IN), 3=3V3(OUT) | IN/GND/OUT 与 SOT-89 引脚（含中间 TAB）一致；散热焊盘面积 |
| U4 | 1×4P 直插 2.54（AHT20） | CONN-TH_4P-P2.54 | 1=SCL, 2=GND, 3=SDA, 4=3V3 | 座序与模块丝印 SCL/GND/SDA/VDD 一致；用 4P 线引出还是直插 |
| U5 | 1×4P 直插 2.54（BMP280） | CONN-TH_4P-P2.54 | 1=SCL, 2=GND, 3=SDA, 4=3V3 | 同上；BMP280 的 SDO 接法决定 0x76/0x77 |
| H1 | 1×6P 直插 2.54（BME280 备用） | CONN-TH_LAIL-PZ2.54-6P-L | 1=3V3, 2=GND, 3=SCL, 4=SDA, 5=3V3, 6=GND | **是否装**；不装则只留焊盘并丝印标注；CSB/SDO 现为文字标注，需按模块接 1/5、2/6 |
| J1 | PH2.0 2P 电池座 | CONN-TH_2P-P2.00 | 1=BAT_RAW, 2=BAT- | 出线方向、插头高度、丝印正负极 |
| J2 | 1×6 弯排针（烧录） | HDR-TH_6P-P2.54-V-M-2 | 1=TX, 2=RX, 3=GND, 4=3V3, 5=GPIO0, 6=RST | 弯针朝向（烧录时线不压板）、间距 |
| SW1/SW2 | 3.9×3×2 mm 立贴轻触 | SW-SMD_L3.9-W3.0-P4.45 | SW1: 1=RST, 2=GND；SW2: 1=GPIO0, 2=GND | 侧按操作面朝向、外壳开孔位置 |
| U1 | **裸 ESP-12F 模块**（直接贴焊） | WIFIM-SMD_ESP-12F | 半孔焊盘：RST/EN/GPIO0/2/4/5/12/13/14/15/16/TX/RX/3V3/GND 等 | 22 个焊盘与 2.0 mm 间距、模块 24×16 mm 外形、**天线在哪一端**；焊盘长度决定模块悬出板边的距离 |
| C3 | 470 µF **贴片铝电解**（φ8，脚距 9.3 mm） | CAP-SMD_BD8.0… | — | 高度（限制整板厚度） |

- ESP-12F 裸模块：用万用表逐脚确认 3V3/GND/EN/GPIO0/2/4/5/12/13/14/15/16/TX/RX 与半孔焊盘的对应；确认天线在 16 mm 短边的哪一侧（决定模块朝向与净空方向）；半孔焊盘建议按实测宽度做焊盘，回流后不悬空。
- 电容材质：C1 10 µF 是 0805 X5R MLCC（50 V），C2 100 µF 是 CASE-C 6032 钽电容（**下单换 10 V 以上**，6.3 V 在 VSYS 上余量不足），C3 470 µF 是 φ8 贴片铝电解；三种封装互不通用，BOM 不能混填。
- AHT20 / BMP280 模块：核对 4P 端子/焊盘顺序（实物丝印为 SCL/GND/SDA/VDD）、VDD 范围（2.0–5 V）和板载上拉；AHT20 固定 0x38，BMP280 通常 0x76（SDO 决定，个别批次 0x77）。
- 4P 端子线：线色/线序可能和丝印不一致，逐根用万用表确认后再插；确认端子规格（常见 1.0 mm 4P）以便选载板座。
- 统一记录格式：**长×宽×高、焊盘间距与顺序、连接器出线方向、离板高度**——直接作为 EasyEDA 封装与 3D 干涉依据。

#### 6.1.2 板框的三条硬约束

板框不是先画个 65×50 再往里塞，而是由三处反推：

1. **壳体内部净尺寸**（内壁到内壁，考虑拔模斜度）→ 外形上限；
2. **安装柱位置与高度** → 4×M2.5 孔坐标、底面元件允许高度；
3. **USB-C 开孔位置与中心高度** → 由 U2 上 Type-C 座的实际位置反推，**必须在布局前锁死**，否则装进壳插不上线。

另外两项一起定：**传感器通风口/百叶位置**（决定 U4/U5 放哪一侧）、**天线朝向**（不得对金属件或电池）。

#### 6.1.3 电池方案

- 18650 还是 14500？电池盒尺寸与固定方式（粘壳内 / 板上卡座）；
- 电池引线从哪个方向进 J1；
- 布局分区顺序：`J1 → U2(BAT+/OUT+) → Q1/D1 → U3 → 3V3`，大电流路径尽量短直。

#### 6.1.4 工艺参数

| 项 | 取值 |
|---|---|
| 层数 / 板厚 / 铜厚 | 2 层 / 1.6 mm / 1 oz |
| 最小线宽、间距 | 0.127 mm / 0.127 mm（嘉立创标准） |
| 过孔 | 0.3 mm 孔 / 0.6 mm 焊盘，孔环 ≥0.13 mm |
| 板边铜距 | ≥0.3 mm |
| 贴片方式 | 嘉立创贴片（需 BOM + 坐标文件；无源件均为 Basic）或全手焊 |
| 板下通风长槽 | 属于铣槽，下单时勾选并给尺寸 |
| 表面处理 | 沉金或喷锡，颜色不限 |

#### 6.1.5 EDA 侧开工顺序

1. 打开 PCB1，先画**板框 + 4 个定位孔**（没有板框，导入的器件无处安放）；
2. `easyeda pcb import-changes` 导入 P1 + P2 的全部器件；
3. `easyeda pcb config` 设设计规则，给 `USB_5V/VSYS/3V3/GND/BAT+/OUT+` 建电源网络类；
4. 布局 → **用户确认** → 再布线（确认前不做整板布线）；
5. 壳体未定时，先做"模块摆放验证板"：65×50 矩形 + 4×M2.5，按实测外形摆一遍并导出正反面图看干涉，**先不布线**；壳体尺寸确定后只改板框和孔位，封装与网络不动。

---

## 7. 固件方案（待实施，尚未写入工程）

新配置**自包含**，不再使用 `weatherstation/base.yaml`、`weatherstation/living_room/` 软链接和 `sensors/bme280.yaml`（旧配置仍保留 BME280）；只复用 `common/base.yaml` 的 WiFi/API/OTA/日志/重启按钮（`!secret` 按 `common/` 目录解析）。

> 下列 YAML 是建议方案，当前尚未替换 `weatherstation_livingroom.yaml`，也未编译。

```yaml
substitutions:
  devicename: weatherstation
  location_id: livingroom

<<: !include common/base.yaml

esphome:
  name: ${devicename}-${location_id}
  on_boot:
    priority: -100
    then:
      # delayed_on_off 会把初始状态压住 100 ms，先等它发布
      - delay: 250ms
      - if:
          condition:
            binary_sensor.is_on: usb_power
          then:
            - deep_sleep.prevent: deep_sleep_1
            - logger.log: "USB power present: staying awake"
          else:
            - deep_sleep.allow: deep_sleep_1
      # 先采样，再连 WiFi：传感器少受自热影响，14500 也少受 WiFi 压降影响
      - component.update: aht20_1
      - component.update: bmp280_1
      - component.update: battery_voltage
      - delay: 400ms   # AHT20 首读约 80 ms（繁忙会重试）+ BMP280 16x 温压约 76 ms
      - wait_until:
          condition:
            wifi.connected:
          timeout: 15s
      - wait_until:
          condition:
            api.connected:
          timeout: 10s
      - if:
          condition:
            binary_sensor.is_off: usb_power
          then:
            - delay: 500ms    # 让 API 把状态发出去
            - if:
                condition:
                  lambda: 'return id(battery_voltage).has_state() && id(battery_voltage).state < 3.50;'
                then:
                  - logger.log: "Battery low: sleeping 30 min"
                  - deep_sleep.enter:
                      id: deep_sleep_1
                      sleep_duration: 30min
                else:
                  - deep_sleep.enter: deep_sleep_1

esp8266:
  board: nodemcuv2

i2c:
  sda: D1
  scl: D2
  scan: false          # 首次 bring-up 临时改 true：应看到 0x38（AHT20）和 0x76（BMP280）

sensor:
  # AHT20：温度 + 湿度；二合一模块，3.3 V 供电，固定地址 0x38
  - platform: aht10
    id: aht20_1
    variant: AHT20
    address: 0x38
    update_interval: 60s
    temperature:
      name: "Temperature"
      accuracy_decimals: 1
    humidity:
      name: "Humidity"
      accuracy_decimals: 1

  # BMP280：只对外暴露气压；温度仅内部诊断，避免 HA 出现第二个温度实体
  - platform: bmp280_i2c
    id: bmp280_1
    address: 0x76          # SDO 接 GND 为 0x76，接 3V3 为 0x77
    update_interval: 60s
    temperature:
      internal: true
      oversampling: 16x
    pressure:
      name: "Pressure"
      oversampling: 16x
      accuracy_decimals: 1

  # 电池分压：OUT+ -- 470k -- A0 -- 100k -- GND；4.2 V -> 0.737 V
  - platform: adc
    pin: A0
    id: battery_voltage
    name: "Battery Voltage"
    update_interval: 60s
    samples: 16
    sampling_mode: avg
    # ESP8266 ADC 固定 0-1 V，ESPHome 不支持在 ESP8266 上写 attenuation
    filters:
      - multiply: 5.7          # (470k + 100k) / 100k
    on_value:
      then:
        - lambda: |-
            float v = x;
            float pct;
            if (v >= 4.15f) pct = 100.0f;
            else if (v >= 3.60f) pct = 20.0f + (v - 3.60f) / 0.55f * 80.0f;
            else if (v >= 3.30f) pct = 5.0f + (v - 3.30f) / 0.30f * 15.0f;
            else if (v >= 3.00f) pct = (v - 3.00f) / 0.30f * 5.0f;
            else pct = 0.0f;
            if (pct < 0.0f) pct = 0.0f;
            if (pct > 100.0f) pct = 100.0f;
            id(battery_percent).publish_state(pct);

  # 电量百分比由 battery_voltage 的 on_value 驱动，自己不走轮询
  - platform: template
    id: battery_percent
    name: "Battery Level"
    unit_of_measurement: "%"
    device_class: battery
    state_class: measurement
    accuracy_decimals: 0
    update_interval: never

deep_sleep:
  id: deep_sleep_1
  sleep_duration: 5min
  # 不要设 run_duration：prevent 生效时 begin_sleep 会忙循环

binary_sensor:
  # USB 5V -- 100k -- GPIO14 -- 180k -- GND；不要开内部下拉
  - platform: gpio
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
            - delay: 500ms
            - if:
                condition:
                  binary_sensor.is_off: usb_power
                then:
                  - logger.log: "USB removed: sleeping"
                  - deep_sleep.enter: deep_sleep_1

# 深睡设备不需要 API 重连超时重启
api:
  reboot_timeout: 0s
```

> **换回 BME280（可选）**：若已有 BME280，删除上面两个传感器块，改用 `platform: bme280_i2c`、`id: bme280_1`、`address: 0x76`，并保留 `temperature`/`pressure`/`humidity` 三个命名实体；同时把 `on_boot` 里的两次 `component.update` 合并为 `component.update: bme280_1`。6 脚 BME280 模块需 CSB 接 3V3、SDO 接 GND，BOM 相应换回 GY-BME280/CJMCU-280。

### 行为说明

- 不再有 MQTT / Domoticz；温湿压、电池电压/电量、USB 状态都通过 HA API 出现。
- 温度/湿度来自 AHT20，气压来自 BMP280；BMP280 温度只做内部诊断，HA 中只有一个 Temperature 实体。
- 不设 `run_duration`；靠 `wait_until` 超时 + 显式 `deep_sleep.enter`。
- `deep_sleep.enter` 会绕过 `prevent`，所以 `on_release` 两次复查 USB。
- 电池低于 3.50 V 改 30 分钟醒一次；插 USB 后下一次唤醒保持在线。
- 纯 API 无 retain：HA 10 s 内没连上，本次数据会丢；不能接受就加 MQTT retained。
- 旧 Domoticz 版本留在 git 历史；其他房间配置不动。

---

## 8. PCB 设计流程（EasyEDA Pro / easyeda-agent）

用 `easyeda-agent` skill 操作嘉立创 EDA 专业版，按 skill 的验证流程执行：

1. `easyeda health` 确认内置浏览器、工程、文档可用；先做快照。
2. 新建工程/文档（如 `weatherstation-battery-carrier`），不要改现有 BL0906 工程。
3. **原理图**：把 4 个模块做成带真实引脚/焊盘的器件或连接器符号；画负载共享、分压、USB 检测、GPIO16–RST、可选 USB 唤醒、ESP-12F 支持电路；标网络名、NC、电源域。
4. 核对每个模块的引脚顺序与实测一致；回读连接关系并让用户确认原理图。
5. **PCB 布局**：按机械尺寸放模块；先保证 Type-C 出板边、ESP-12F 天线净空、AHT20+BMP280 模块远热源且在通风区；放安装孔、测试点、丝印。按 skill 要求展示最新布局并**取得用户确认后再整板布线**。
6. 布线、铺铜、DRC；修复后重新自检（连续两轮，含保存重载和新回读）。
7. 保存 → 重载 → 回读/渲染；导出 Gerber、BOM、坐标文件给嘉立创。
8. 交付原理图 PDF/图片、PCB 正反面、Gerber/BOM 和未覆盖项。

---

## 9. 实施顺序

1. 买/确认模块，逐脚测量并记录尺寸、引脚、连接器方向；确认 AHT20 / BMP280 模块（或二合一模块）的 16×16 mm 外形与 4P 端子/焊盘，并用万用表核对线序——逐项清单见第 6.1.1 节。
2. 写并编译固件配置（与 PCB 并行）。
3. EasyEDA 原理图 → 用户确认 → PCB 布局 → 用户确认 → 布线/DRC → 导出。
4. 打板、焊接模块和分立件；先不接电芯，用限流电源测 3V3/Vsys/充电/切换。
5. 接保护后的电芯，测充电电流、充满截止、拔 USB 无倒灌、深睡电流。
6. UART 首次烧录（GPIO0 拉低）；之后 USB 在线时 OTA。
7. 新配置只对改造后的板子有效；旧 NodeMCU 上 A0/GPIO14 是悬空/板载分压，不要直接烧新配置验证。

---

## 10. 验证清单

1. **上电前**：万用表测 B+/OUT+/Vsys/3V3/GND 无短路；确认电池极性；确认 TP4056 模块确有 DW01+8205；用万用表逐根核对 4P 线序，**VDD/GND 绝不能接反**。
2. **电源**：限流 100 mA 上电，3V3 稳定 3.3 V；插 USB 时 Vsys≈4.5–4.6 V，拔掉后≈电池电压。
3. **切换**：插 USB 时 AO3401 栅极≈5 V、Vgs 为正、电池只充电；拔掉后栅极≈0 V、P-MOS 导通、无倒灌；示波器看插拔瞬间 3V3/RST 无复位。
4. **充电/保护**：充电电流约 500 mA（14500 可降到 300 mA）；充满后 TP4056 截止，设备继续由 USB 供电；PTC 和 DW01 工作正常。
5. **静态电流**：拔 USB 测电芯端，深睡 **35–50 µA**；>200 µA 查 USB 分压、GPIO 上下拉、TP4056 漏电、AHT20/BMP280 模块板载 LDO。接上二合一模块后必须复测；厂商标称休眠 0.25 µA，但整机以实测为准（见第 11 节）。
6. **I2C 与地址**：首次 bring-up 把 `scan:` 改 `true`，应看到 **0x38（AHT20）和 0x76（BMP280）**；若 BMP280 显示 0x77 就改配置；日志无 `Communication with I2C device failed`；地址冲突、上拉过强或 4P 线接触不良都会导致读写失败。
7. **读数**：AHT20 温度/湿度与参考表对比，湿度在 20–80% RH 合理；BMP280 气压与本地气象站对比；HA 只应出现一个 `Temperature`（AHT20），BMP280 温度不建实体；用温枪/手摸确认板热不影响读数。
8. **ADC/USB 检测**：万用表对比 `Battery Voltage`（3.6/3.9/4.1 V）；GPIO14 插 USB≈3.2 V、拔掉≈0 V；低电分支在 3.50 V 以下进入 30 分钟睡眠。
9. **唤醒/HA/OTA**：USB 供电时看日志：AHT20/BMP280/电池采样 → WiFi → API → `Beginning sleep`；5 分钟后再次唤醒；HA 实体正常；USB 在线时 OTA。
10. **电池兼容性**：分别用 18650（500 mA）和 14500（300–500 mA）测充电电流和续航；**14500 必须是 3.7 V 锂离子，LiFePO4 禁用**；换电池盒后载板/固件不变。

---

## 11. 风险与注意事项

- **ESP-12F 自身不是静态电流来源**：裸模块没有 LDO/串口芯片，深睡就是 ESP8266 的芯片级电流；若实测偏高，按本节其他条目排查，不要再找"拆 AMS1117"。
- **ESP-12F 贴焊与返修**：裸模块直接回流在载板上，焊盘做错或模块损坏都难以单独更换；布局前确认焊盘几何，回流时天线端外伸、避免受热变形。
- **模块引脚顺序差异**：画板前必须逐脚测量；封装错了整板报废。
- **C2 钽电容耐压**：C2（100 µF，CASE-C 6032）挂在 VSYS，USB 供电时最高约 4.6 V。6.3 V 型号只有约 27% 余量，低于钽电容常规 ≤50% 降额；下单时换 10 V/16 V 同容值，别按 BOM 原型号直接买。
- **天线净空/热隔离与通风**：ESP-12F 天线下方铺铜会掉 WiFi；模块/AHT20 靠近 TP4056/LDO 会测高温度、湿度偏低，且湿度需要通风，不能完全密封。
- **二合一模块的静态电流**：厂商标称工作 23 µA、休眠 0.25 µA，但模块支持 2.0–5 V，内部很可能带 LDO；接 3.3 V 后以整机实测为准（目标仍为 35–50 µA）。若明显偏高，先查模块板载 LDO 和上拉。
- **I2C 地址/重复温度实体**：AHT20 固定 0x38，BMP280 通常 0x76（个别批次 0x77），二者不冲突；BMP280 温度必须 `internal: true`，否则 HA 会出现两个 Temperature。
- **AHT20 首读与上拉**：AHT20 转换约 80 ms，繁忙时驱动会重试；若 `on_boot` 等待不足或模块上拉异常，首次发布可能为空。
- **4P 端子线序**：模块自带的端子线颜色/顺序不同批次可能不同，不能按颜色接；必须先按模块丝印、再用万用表确认 VDD 与 GND，反接会烧模块。20 cm 线在壳内固定，避免反复弯折、与 ESP-12F 天线平行走线。
- **裸电芯**：TP4056 带保护模块是唯一保护；再加 PTC，第一次充电有人值守。
- **14500 型号**：必须是 3.7 V 锂离子；LiFePO4 14500（3.2 V 标称）会被 4.2 V 过充。14500 容量小、内阻大，5 分钟上报只有 1.5–3 周，且电压/SOC 读数比 18650 更粗。
- **负载共享分立件**：没有可靠的现成 3.3 V 负载共享模块，载板必须保留 AO3401/2N3906/SS34 这组小电路。
- **P-MOS 关断余量**：必须用 PNP 驱动；只用电阻分压时 Vgs 接近 0，热态可能微导通。
- **深睡唤醒线**：GPIO16–RST 漏接会睡死。
- **USB 插入唤醒**：不加 NPN 复位电路，深睡中插 USB 最多 5 分钟才上线。
- **纯 API 丢数据**：HA 10 s 内没连上，本次唤醒数据会丢。
- **EasyEDA 依赖现场**：skill 需要打开 Web EDA、工程和文档；连接/版本异常按 skill 的环境配置处理，不擅自切换桌面版。

---

## 12. 参考

- TP4056 负载共享/电源路径原理与开源小板：
  - <https://github.com/DoImant/TP4056-Power-Path-PCB>
  - <https://github.com/wagiminator/Power-Boards/tree/master/LiPo_Charger_LS_TP4056>
  - <https://www.yy-ic.com/blog/can-tp4056-charge-a-battery-while-powering-the-load-load-sharing-and-power-path-explained>
- ESPHome 组件文档：
  - deep_sleep: <https://esphome.io/components/deep_sleep/>
  - ADC: <https://esphome.io/components/sensor/adc/>
  - AHT10/AHT20: <https://esphome.io/components/sensor/aht10/>
  - BMP280: <https://esphome.io/components/sensor/bmp280/>
  - BME280（可选换回）: <https://esphome.io/components/sensor/bme280/>
  - API: <https://esphome.io/components/api/>
