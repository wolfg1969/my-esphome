# 电池供电空气质量传感器设计（PMS5003）

> 状态：**设计文档，未实施**。  
> 现有 `weatherstation_zhuwo.yaml` 保持原样（NodeMCU + BMP280/DHT11 + PMS5003 + MQTT/Domoticz）。  
> 本文是 PMS5003 独立电池站的待实施方案，尚未写入工程、尚未编译、尚未打板。

---

## 1. 背景与目标

`weatherstation_zhuwo` 目前把 PMS5003 挂在 NodeMCU 上：UART `rx_pin: D6`、9600，`D0` 控制供电，每 1800 s 开 20 s 采一次 PM2.5/PM10，再通过 MQTT 发到 Domoticz（idx 96/97）。温湿压和颗粒物绑在同一台 USB 供电的节点上，颗粒物传感器的高功耗和风扇噪声都不适合长期在线。

目标：

- PMS5003 做**独立电池设备**，18650/14500 供电，USB-C 充电；
- 深睡为主，按设定间隔唤醒采样；默认 **30 分钟**一次；
- 通过 ESPHome 原生 API 直接进 Home Assistant，不再走 MQTT/Domoticz；
- 上报 PM1.0 / PM2.5 / PM10、电池电压/电量、USB 状态；
- USB 插入时保持在线，方便 HA 和 OTA；
- 继续使用现成的 TP4056 保护 + 低静态 LDO + 负载共享思路，降低新器件数量。

关键约束：

- **PMS5003 是 5 V 器件**，工作电流 ≤100 mA，待机 ≤200 µA；ESP8266 是 3.3 V，必须加 5 V 升压。
- **上电后约 30 s 数据才稳定**（ESPHome `pmsx003` 的 `STABILISING_MS = 30000`）。预热时间直接决定每次采样的能耗和续航。
- **不能直接照搬 ESPHome `pmsx003` 的被动/睡眠模式**：`update_interval > 30 s` 时组件会用 `millis()` 计时，在 `update_interval - 30 s` 时才唤醒传感器；而深睡唤醒后计时从 0 开始，设备在 5 分钟窗口内根本等不到测量。因此本设计固定 `update_interval: 0s`（主动连续模式），**由硬件控制 PMS5003 的 5 V 通断**。
- 深睡时 ESP8266 的 GPIO 变为高阻，5 V 开关必须有外部下拉，保证休眠期间 PMS 彻底断电。
- 电池是裸电芯时，TP4056 带 DW01A + 8205A 的保护模块是唯一保护；LiFePO4 14500 禁用。

---

## 2. 总体方案

```
USB-C 5V ── TP4056+DW01A ── 18650/14500（经 PTC）── Vsys
                 │                                   │
                 │                                   ├── HT7833 ── 3V3 ── ESP-12F
                 │                                   │
                 │                                   └── AO3401 开关 ── 5V 升压 ── PMS5003
                 │                                            ▲
                 │                                       GPIO14（高=开）
                 │
                 └── 电池分压 → A0；USB 检测分压 → GPIO4

GPIO16 ── 470 Ω ── RST（定时唤醒）
PMS5003 TX ── 1k ── D6（GPIO12，软串口 9600）
```

- USB 插入：负载由 USB 经 SS34 供电，电池只充电；GPIO4 检测到 VBUS 后 `deep_sleep.prevent`，设备保持在线，每 30 分钟测一次。
- USB 拔出：AO3401 导通，电池经 HT7833 给 ESP 供电；下次采样结束后重新深睡。
- 电池模式：每次唤醒 → 打开 5 V → 等 PMS 稳定 30 s → 读一帧 → 发 API → 关 5 V → 深睡。
- PMS5003 的 5 V 由 P-MOS 开关控制；深睡时 GPIO14 高阻，外部 100k 下拉保证 P-MOS 关断。

---

## 3. 模块与物料清单

| 模块/器件 | 建议规格 | 数量 | 说明 |
|---|---|---|---|
| ESP-12F 最小板/转接板 | 2×8 2.54 mm 排针；**无 LDO 或可拆 AMS1117** | 1 | 3V3 由载板 HT7833 提供；板载 LDO 会毁掉续航 |
| PMS5003 | 5 V，UART 9600，8P 排线（常见 1.25 mm，以实物为准） | 1 | 只接 5V/GND/TX；SET/RESET 悬空（内部上拉），**不要**在 5V 断电时把它们接到 3.3V |
| 5 V 升压模块 | 5 V/1 A，优先选带 EN 的型号；否则用 P-MOS 切输入 | 1 | 峰值 100 mA；空载/关断电流要低 |
| AO3401 | SOT-23 P-MOS | 2 | 一组负载共享，一组 5V 开关 |
| 2N3904 | SOT-23/TO-92 NPN | 1 | 驱动 5V 开关 P-MOS 栅极 |
| 2N3906 | SOT-23/TO-92 PNP | 1 | 负载共享栅极驱动 |
| TP4056 Type-C 充电保护模块 | DW01A + 8205A，5 V/1 A | 1 | 裸电芯的唯一保护；RPROG 按电芯容量改 |
| HT7833 LDO | 3.3 V/500 mA，静态 4 µA | 1 | 或 HT7333 + 470 µF |
| 电池盒 | 18650 或 14500，外接引线 | 1 | 裸电芯；JST-PH 2P |
| PTC 自恢复保险丝 | 2 A | 1 | 串在 B+ |
| SS34 | SMA 肖特基 | 1 | USB 5V → Vsys |
| 电阻 | 10k×3、100k×4、470k、180k、470 Ω、1k | | 见第 5 节 |
| 电容 | 100 nF×4、10 µF、100 µF、470 µF×2 | | 5V 输出 470 µF 靠近 PMS；输入 100 µF |
| 编程排针 | 1×6 2.54 mm（TX/RX/GND/3V3/GPIO0/RST） | 1 | 首次 UART 烧录 |
| 电池连接器 | JST-PH 2P 或焊盘 | 1 | 防反插，丝印标极性 |
| 按键 | RST / GPIO0 | 2 | 最小板自带则可省 |
| M2.5 铜柱/螺丝 | 4 | | 安装孔 |
| USB 5V/2A 充电头 | 1 | | 500 mA 充电 + PMS 峰值 |

说明：PMS5003 的 8P 线里通常有两组 VCC/GND 加 SET/RESET/TX/RX，线色不同批次可能不同；**按数据手册和万用表逐根确认**，不要按颜色接。

---

## 4. 功耗与续航估算

PMS5003 数据手册标称：工作电压 5 V，工作电流 ≤100 mA，待机电流 ≤200 µA；上电后约 30 s 数据稳定。按以下假设计算：

- 每次唤醒：PMS 30 s 预热 + 10 s 数据窗口，按 100 mA @ 5 V 计；
- ESP8266 唤醒约 12 s，平均 80 mA @ 3.3 V；
- 5 V 升压效率 85%，HT7833/LDO 效率按 90%；
- 深睡电流 50 µA；
- 18650 3000 mAh、14500 800 mAh，均按 80% 可用容量。

单次采样在 3.7 V 侧约 **2.0–2.3 mAh**：

| 采样间隔 | 每天次数 | 每天耗电 | 18650（2400 mAh 可用） | 14500（640 mAh 可用） |
|---|---|---|---|---|
| 15 分钟 | 96 | ≈200 mAh | 约 12 天 | 约 3 天 |
| 30 分钟 | 48 | ≈100 mAh | 约 24 天 | 约 6 天 |
| 60 分钟 | 24 | ≈50 mAh | 约 48 天 | 约 13 天 |

注意：

- 如果实测 PMS 平均电流只有 50 mA，或用 20 s 预热，续航大约翻倍；**必须用电量表实测一次周期**，不要只信标称值。
- 如果预热需要 2–3 分钟（风扇/激光稳定慢的个体），30 分钟间隔的续航会掉到一周左右；这时应把间隔改成 60 分钟。
- 深睡目标 **<100 µA**（ESP 35–50 µA + 保护板漏电）；5V 升压和 PMS 必须完全断电，否则待机 200 µA + 升压静态电流会明显吃掉续航。

---

## 5. 载板电路

### 5.1 电源路径

电源路径与 `docs/weatherstation-battery.md` 保持一致：

```
USB-C 5V (TP4056 IN+) ──┬── SS34 ── Vsys ── HT7833 ── 3V3 ── ESP-12F
                        │             ▲
                        │             └─ AO3401（负载共享）
                        │
                        └── 2N3906 栅极驱动

电池 + ── PTC ── TP4056 B+      TP4056 OUT+ ── AO3401 D
电池 - ───────── TP4056 B-      TP4056 OUT- ── GND
```

5 V 支路：

```
Vsys ── AO3401(S) ── AO3401(D) ── 5V 升压 IN ── 5V 升压 OUT ── PMS5003 VCC
                 G ── 100k ── S
                 G ── 2N3904 C
GPIO14 ── 10k ── 2N3904 B；B ── 100k ── GND；E ── GND
```

- GPIO14 为高：NPN 导通，P-MOS 栅极被拉到约 0 V，5 V 支路导通。
- GPIO14 为低/高阻（深睡）：NPN 关断，100k 把栅极拉回 Vsys，P-MOS 关断。
- 在 GPIO14 对 GND 另加 **100k 下拉**，保证上电和深睡期间默认断电。
- 若升压模块自带 EN（高电平使能），可省掉 P-MOS/NPN：GPIO14 → EN，EN 对 GND 加 100k 下拉；**上电默认必须是关断状态**。
- 5V 输出加 **470 µF**，PMS VCC 旁再加 100 nF；升压输入加 100 µF，抑制 PMS 启动时的电流冲击。

### 5.2 PMS5003 接口

| PMS 引脚 | 接法 |
|---|---|
| VCC | 5 V 开关后的 5V；两路 VCC 都接 |
| GND | 系统地；两路 GND 都接 |
| TX | → 1k 串联电阻 → ESP8266 D6（GPIO12） |
| RX | 不接（PMS 默认主动连续输出，不需要命令） |
| SET | 悬空即可（内部上拉，默认正常工作）；**不要**接到常开的 3.3V，5V 断电时会通过 ESD 二极管倒灌 |
| RESET | 悬空即可；同上 |

- UART：9600、8N1；ESPHome 在 D6 上使用软件串口。D6/GPIO12 是 ESP8266 的 MTDI 启动引脚，**必须加 10k 下拉到 GND**，否则 PMS 上电时 TX 的高电平可能让芯片以错误的 flash 电压启动。本设计中 PMS 在启动阶段是断电的，下拉进一步保证安全。
- 如果实测软串口有丢帧/校验错误，可改用 **D7（GPIO13）硬件串口 + `logger: baud_rate: 0`**：ESPHome 会用 UART0 swap（RX=GPIO13，TX=GPIO15）。代价是串口日志关闭，API 日志仍可用。
- PMS 的 TX 是 3.3 V 逻辑，可直接接 ESP；1k 串联电阻用于限制 PMS 断电时通过 TX 引脚的回灌电流。

### 5.3 上电与采样时序

```
上电/唤醒
  ├─ GPIO14 默认低 → 5V 关
  ├─ 读 USB 检测、电池电压
  ├─ 电池 <3.50 V 且 USB 不在 → 直接睡 30 分钟（跳过采样）
  └─ 否则：
       ├─ GPIO14 高 → 5V 开
       ├─ 同时连 WiFi/API（与 PMS 预热并行）
       ├─ 等 30 s（PMS 稳定）
       ├─ 等 PM2.5 有状态（最长 15 s）
       ├─ 再等 5 s 让数据刷新
       ├─ GPIO14 低 → 5V 关
       ├─ 等 API 发完（约 1 s）
       └─ USB 不在 → deep_sleep.enter
```

- PMS 预热与 WiFi 连接并行，避免串行等待。
- USB 在线时不深睡；`interval: 30min` 重复执行采样脚本。
- USB 中途拔掉：等当前采样脚本结束后再睡，避免数据半途丢失。

### 5.4 ESP-12F 支持电路

与 `weatherstation-battery.md` 相同：

- EN → 10k → 3V3；GPIO15 → 10k → GND；GPIO0 → 10k → 3V3 + 按键；GPIO2 → 10k → 3V3；
- RST → 10k → 3V3，RST → 100 nF → GND，复位按键；GPIO16 → 470 Ω → RST；
- **拆掉/不装 ESP-12F 最小板的 AMS1117**；
- 烧录排针 TX/RX/GND/3V3/GPIO0/RST；
- D6（GPIO12）加 10k 下拉；GPIO14 加 100k 下拉；GPIO4 输入不要开内部上拉/下拉。

### 5.5 网络表（建议）

| 网络 | 连接 |
|---|---|
| `USB_5V` | TP4056 IN+、SS34 阳极、2N3906 E、USB 检测 100k、10k 泄放 |
| `VSYS` | SS34 阴极、AO3401 S、HT7833 IN、5V 支路 P-MOS S、10 µF + 100 µF |
| `3V3` | HT7833 OUT、ESP-12F 3V3、470 µF + 100 nF |
| `5V_PMS` | 升压 OUT、470 µF、PMS VCC、100 nF |
| `BAT+` | 电池 + → PTC → TP4056 B+ |
| `BAT-` | 电池 - → TP4056 B- |
| `OUT+` | TP4056 OUT+、AO3401 D、470k 分压上端 |
| `GND` | TP4056 IN-/OUT-、所有模块 GND、升压 GND、PMS GND |
| `A0` | 470k/100k 中点 → ESP-12F TOUT |
| `GPIO4` | USB 检测 100k/180k 中点 |
| `GPIO14` | 10k → NPN B；100k 下拉 |
| `RST` | 10k 上拉、100 nF、按键、GPIO16（470 Ω） |
| `D6` | PMS TX → 1k → GPIO12；10k 下拉 |
| `TX/RX` | GPIO1 / GPIO3 → 编程排针 |

---

## 6. PCB 设计约束

- 2 层、1.6 mm FR4、1 oz 铜，嘉立创常规工艺；目标尺寸约 **70×55 mm**（按 PMS 和电池盒实测调整），4× M2.5 安装孔。
- **ESP-12F 天线净空**：天线下方/周围不铺铜，放板边或开槽；升压电感和开关节点远离天线。
- **升压布局**：输入电容 → 电感 → 开关管/二极管 → 输出电容的环路尽量小；开关节点不铺铜；升压输出 470 µF 靠近 PMS 接口。
- **5V 路径**：PMS 峰值 100 mA，走线 ≥0.5 mm；升压输入约 135–200 mA，走线 ≥0.6 mm；电池/充电 1 A 走 ≥1.0 mm 或铺铜。
- **PMS 接口**：8P 座/焊盘放板边，留出线缆弯折和 strain relief 空间；PMS 本体在壳内固定，不要仅靠排线悬挂。
- **功率地与信号地**单点汇合；电池分压、USB 分压靠近 ESP，远离升压大电流环路。
- **D6 下拉电阻**靠近 ESP-12F；**GPIO14 下拉**靠近 NPN 基极。
- 丝印标出 PMS 5V/GND/TX、电池极性、GPIO14 开关、测试点（5V_PMS、3V3、GND、D6）。

---

## 7. 固件方案（待实施，尚未写入工程）

新配置**自包含**，复用 `common/base.yaml` 的 WiFi/API/OTA/日志/重启按钮；不再使用 `weatherstation/base.yaml` 和 Domoticz/MQTT。

> 下列 YAML 是建议方案，当前尚未写入工程、未编译。现有 `weatherstation_zhuwo.yaml` 保持不变，等新设备做好并验证后再决定是否移除旧 PMS 节点。

```yaml
substitutions:
  devicename: airquality
  location_id: zhuwo

<<: !include common/base.yaml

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
            - logger.log: "USB power present: staying awake"
          else:
            - deep_sleep.allow: deep_sleep_1
      - component.update: battery_voltage
      - wait_until:
          condition:
            lambda: 'return id(battery_voltage).has_state();'
          timeout: 2s
      - if:
          condition:
            and:
              - binary_sensor.is_off: usb_power
              - lambda: 'return id(battery_voltage).has_state() && id(battery_voltage).state < 3.50;'
          then:
            - logger.log: "Battery low: skipping measurement"
            - deep_sleep.enter:
                id: deep_sleep_1
                sleep_duration: 30min
          else:
            - script.execute: measure_air
            - wait_until:
                condition:
                  wifi.connected:
                timeout: 15s
            - wait_until:
                condition:
                  api.connected:
                timeout: 10s
            - delay: 1s
            - if:
                condition:
                  binary_sensor.is_off: usb_power
                then:
                  - deep_sleep.enter: deep_sleep_1

esp8266:
  board: nodemcuv2

uart:
  # 软串口；D6/GPIO12 必须加 10k 下拉
  rx_pin: D6
  baud_rate: 9600

# 5V 开关：高电平导通；上电默认关断
switch:
  - platform: gpio
    pin: D5            # GPIO14
    id: pms_power
    name: "PMS Power"
    internal: true
    restore_mode: ALWAYS_OFF

script:
  - id: measure_air
    mode: single
    then:
      - switch.turn_on: pms_power
      - delay: 30s            # PMS 上电稳定；实测不足再加
      - wait_until:
          condition:
            lambda: 'return id(pm_2_5).has_state();'
          timeout: 15s
      - delay: 5s             # 多收几帧，避开上电首帧
      - switch.turn_off: pms_power

interval:
  - interval: 30min           # USB 在线时重复采样；电池模式由深睡驱动
    then:
      - script.execute: measure_air

sensor:
  - platform: pmsx003
    type: PMSX003
    update_interval: 0s       # 主动连续模式；不要设 >=30s 的被动模式
    pm_1_0:
      name: "PM1.0"
      id: pm_1_0
      accuracy_decimals: 0
    pm_2_5:
      name: "PM2.5"
      id: pm_2_5
      accuracy_decimals: 0
    pm_10_0:
      name: "PM10"
      id: pm_10_0
      accuracy_decimals: 0

  # 电池分压：OUT+ -- 470k -- A0 -- 100k -- GND；4.2 V -> 0.737 V
  - platform: adc
    pin: A0
    id: battery_voltage
    name: "Battery Voltage"
    update_interval: 60s
    samples: 16
    sampling_mode: avg
    filters:
      - multiply: 5.7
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
  sleep_duration: 30min
  # 不要设 run_duration：prevent 生效时 begin_sleep 会忙循环

binary_sensor:
  # USB 5V -- 100k -- GPIO4 -- 180k -- GND；不要开内部上拉/下拉
  - platform: gpio
    pin:
      number: D2       # GPIO4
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
      - deep_sleep.allow: deep_sleep_1
      - delay: 2s
      - if:
          condition:
            binary_sensor.is_off: usb_power
          then:
            - wait_until:
                condition:
                  not:
                    script.is_running: measure_air
                timeout: 45s
            - deep_sleep.enter: deep_sleep_1

# 深睡设备不需要 API 重连超时重启
api:
  reboot_timeout: 0s
```

### 行为说明

- 电池模式：每次唤醒执行 `on_boot`，开 5V、等 30 s、读数据、发 API、关 5V、深睡；`interval` 不会生效。
- USB 模式：`deep_sleep.prevent` 生效，设备常在线；`interval: 30min` 重复采样，风扇只在采样窗口内转。
- 低电（<3.50 V）且没有 USB：跳过采样，直接睡 30 分钟，避免把电芯放空。
- `deep_sleep.enter` 会绕过 `prevent`，所以拔 USB 后要二次确认；采集中途拔 USB 会等当前脚本结束再睡。
- 纯 API 无 retain：HA 10 s 内没连上，本次数据会丢；不能接受就加 MQTT retained。
- 现有 zhuwo 站的 PMS5003/MQTT 配置保留到新设备验证完成后再处理。

---

## 8. 外壳与风道

- PMS5003 外形约 50×38×21 mm（以实物为准），有独立的进出风口；外壳必须给进出风口留风道，不能闷在密封腔里。
- 进风口和出风口不要相对封闭；避免把进风口正对墙面或角落。室内使用，不建议直接室外淋雨。
- PMS 本体用 M2/M2.5 柱或卡扣固定，8P 线加 strain relief，不要靠线材承重。
- 电池、充电板、升压板放在与风道隔开的另一半腔体，避免充电热量和灰尘进入光学腔；升压电感远离天线。
- PMS 风扇每 30 分钟转约 40 s，卧室使用要接受短时噪声；对噪声敏感可改 60 分钟。
- 外壳留 USB-C 开口、复位/烧录孔、电池更换开口；丝印标电池极性和 5V 警告。

---

## 9. 实施顺序

1. 买/确认 PMS5003、升压模块、ESP-12F 转接板和电池盒；逐脚测量并记录尺寸、引脚、连接器方向。
2. 先用 USB 供电在面包板/转接板上验证：5V 开关、PMS 数据、D6 软串口、30 s 预热。
3. 写并编译固件配置（与 PCB 并行）；先不接电池，用限流电源测 3V3/5V/开关时序。
4. EasyEDA 原理图 → 用户确认 → PCB 布局 → 用户确认 → 布线/DRC → 导出 Gerber/BOM。
5. 打板、焊接；先不接电芯，测 3V3/Vsys/5V 和充电/切换。
6. 接保护后的电芯，测深睡电流、5V 是否完全关断、PMS 待机漏电。
7. UART 首次烧录（GPIO0 拉低）；之后 USB 在线时 OTA。
8. 实际测一个采样周期的电量，按结果决定 30 分钟还是 60 分钟间隔。

---

## 10. 验证清单

1. **上电前**：万用表测 B+/OUT+/Vsys/3V3/5V_PMS/GND 无短路；确认电池极性；确认 TP4056 模块确有 DW01+8205。
2. **电源**：限流 100 mA 上电，3V3 稳定 3.3 V；USB 时 Vsys≈4.5–4.6 V，拔掉后≈电池电压。
3. **5V 开关**：GPIO14 高时 5V_PMS≈5.0 V；GPIO14 低/深睡时 5V_PMS≈0 V；PMS 断电时测不到回灌电流。
4. **PMS 数据**：上电 30 s 后串口/API 有 PM1.0/2.5/10；与旧 zhuwo 站或参考仪器对比；检查校验错误和丢帧。
5. **D6 启动**：确认 D6 有 10k 下拉；多次冷启动/深睡唤醒不死机、不进入错误 flash 模式。
6. **时序**：日志顺序为 5V 开 → 30 s → 数据 → 5V 关 → `Beginning sleep`；USB 在线时 30 分钟重复采样。
7. **深睡电流**：拔 USB 测电芯端，目标 **<100 µA**；>200 µA 查升压静态电流、PMS 待机、ESP-12F 板载 LDO、TP4056 漏电。
8. **续航实测**：用 USB 电量表或库仑计测一个完整周期，按第 4 节公式复核；若预热超过 30 s，调整 `delay` 并重新估算。
9. **USB/OTA/HA**：插 USB 后保持在线、能 OTA；HA 中 PM 实体、电池电压/电量、USB 状态正常；拔 USB 后按计划深睡。
10. **外壳风道**：PMS 风扇能自由进出风；充电时温升不影响颗粒物读数；线材固定可靠。

---

## 11. 风险与注意事项

- **PMS5003 预热时间**：30 s 是 ESPHome 的默认值，个体可能需要更久；预热不足会导致首帧偏高/偏低。以实测为准，预热越长续航越差。
- **5V 升压的静态电流**：廉价升压模块空载电流可能到 mA 级；必须选带 EN 或加 P-MOS 彻底断电，深睡实测 <100 µA。
- **GPIO14 深睡状态**：ESP8266 深睡时 GPIO 高阻，必须靠外部 100k 下拉让 P-MOS 关断；只靠软件 `restore_mode` 不够。
- **PMS 断电回灌**：5V 断开后不要把 SET/RESET 接到常开的 3.3V，也不要让 ESP 向 PMS RX 输出高电平；本设计只接 PMS TX，且加 1k 串联电阻。
- **D6/GPIO12 启动脚**：必须 10k 下拉；PMS 上电时 TX 空闲高电平可能影响 flash 启动电压。若遇到启动异常，改 D7 硬件串口并关闭串口日志。
- **PMS 电流冲击**：100 mA 峰值会让 14500 电压跌落；5V 输出 470 µF、输入 100 µF，必要时加大。电池内阻大时可能出现 ESP 复位。
- **风扇/激光寿命**：30 分钟一次、每次约 40 s，风扇累计运行约 0.5 h/天；频繁启停仍会磨损，60 分钟间隔更稳妥。
- **灰尘/潮气**：PMS 光学腔怕灰尘和冷凝；外壳风道加防尘网，室内使用，避免厨房油烟直吹。
- **裸电芯**：TP4056 保护模块是唯一保护；再加 PTC，第一次充电有人值守；**LiFePO4 14500 禁用**。
- **纯 API 丢数据**：HA/网络不在线时本次数据丢失；需要保留就加 MQTT retained，但会增加复杂度和功耗。
- **ESPHome 被动模式陷阱**：`pmsx003` 的 `update_interval > 30s` 依赖持续运行，和深睡唤醒不兼容；本设计固定 `0s` + 硬件断电，不要改成 30 分钟。

---

## 12. 参考

- PMS5003 数据手册（Plantower）：电压 5 V、工作电流 ≤100 mA、待机 ≤200 µA、UART 9600、上电约 30 s 稳定。
- ESPHome PMSx003：<https://esphome.io/components/sensor/pmsx003/>
- ESPHome deep_sleep：<https://esphome.io/components/deep_sleep/>
- ESPHome ADC：<https://esphome.io/components/sensor/adc/>
- TP4056 负载共享/电源路径（与天气站电池设计相同）：
  - <https://github.com/DoImant/TP4056-Power-Path-PCB>
  - <https://github.com/wagiminator/Power-Boards/tree/master/LiPo_Charger_LS_TP4056>
