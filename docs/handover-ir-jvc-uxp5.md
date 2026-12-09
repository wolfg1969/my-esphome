# IR 音响遥控（JVC UX-P5）— 设计、实施与遗留问题

> 状态：**已实施并验证**（2026-12-09）。本文档最初是 2026-12-06 的对话移交件
> （目标、码表与引脚分析保留在 §1–§4）；最终实现是独立的 `remote-controller-wt32.yaml`
> （原 `gaming-pc-wol-button-wt32.yaml` 已退役到 `retired/`），并修正了一个关键点：
> `transmit_raw` 必须显式写 `carrier_frequency: 38kHz`，见 §3.5 与 §5。

---

## 1. 目标与背景

给客厅 JVC UX-P5 微型音响加 ESPHome 红外遥控（音量、音源切换等），方法是**复用现有
WT32-ETH01 板**（原 `gaming-pc-wol-button-wt32.yaml`，WoL 唤醒游戏 PC）。一块板两职：
WOL + 音响 IR 中枢；配置更名为 `remote-controller-wt32.yaml`。不新做 PCB。

已定背景（前段对话结论，无需重议）：

- 板的位置就在电视/音响柜里，与音响同柜，视线无遮挡，距离 1–3 m 量级 → 位置理想。
- 用户表态：**只要能拿到码就不要学习功能**；JVC UX-P5 遥控器型号 RM-SUXP5R，用标准
  JVC 16-bit 协议 —— 码表已完整拿到并经波形级核验（见 §3）。
- ESPHome 版本：仓库 venv = **2026.6.5**。所有源码结论读自本仓库
  `.venv/lib/python3.11/site-packages/esphome/` 下的真实组件源码，不是网上二手信息。

## 2. 已定结论速查（全部经源码/波形交叉验证）

| 结论 | 状态 |
|---|---|
| `transmit_jvc` 的 `data` = lirc 码表值**原样填入** | ✅ 波形级验证（§3.1） |
| 码表来源可信（27 键全表见 §4） | ✅ |
| WT32-ETH01 空闲脚：发射 GPIO4、接收 GPIO35 | ✅（含 RMII 修正，§3.3） |
| 最终 YAML（`remote-controller-wt32.yaml`）schema | ✅ `esphome config` 通过 |
| **`transmit_raw` 必须显式 `carrier_frequency: 38kHz`** | ✅ 实测（§3.5）：漏写只有 10–15 cm 偶发 |
| raw 重放（1 带头帧 + 2 无头帧）的实际效果 | ✅ 2026-12-09 实测与原装遥控相当 |
| KEY_SLEEP 是否=待机开关 | ❓ 未核实；现用合成 POWER 0xC5E8（§7） |

## 3. 关键事实与证据

### 3.1 `data` 字段语义（本调查的核心结论）

ESPHome JVC 编码器（`components/remote_base/jvc_protocol.cpp`）：38 kHz 载波、
header `8400/4200`、16 位 **MSB 先发**（`for (mask = 1<<(NBITS-1); mask; mask>>= 1)`）、
1 = `525/1725`、0 = `525/525`、结尾 `mark(525)`。decode 对称，首收位落在 MSB。

验证链（两路独立证据，相互吻合）：

1. **实测波形逐位比对**：cir 仓库的 `RM-SUXP5R.lircd.conf.testdata` 含 OEM 遥控真实
   rawir 捕获。逐位解码 Dimmer(0xCD4A) 和 KEY_SLEEP(0xC5C0)：空口时间序位串与 lirc
   存值的 MSB→LSB 逐位相同 → lirc 存值就是"首发位当 MSB"的 16 位数。
   ESPHome 也是首发位 = data 的 MSB → **两边直接相等，lirc 码原样填 `data`**。
   时序也在容差内（ESPHome 8400/4200/525/1725/525 vs 实测 8519/4068/637/1495/410，
   header 偏差 1.4%/3.2%）。
2. **IRremoteESP8266 交叉验证**：`encodeJVC(address, command) =
   reverseBits((command << 8) | address, 16)`。对 Dimmer 空口反出 addr=0xB3、cmd=0x52，
   `encodeJVC(0xB3, 0x52) = 0xCD4A` = lirc 值 ✓。

**现场核对法（最实用的推论）**：给板子配 `remote_receiver: dump: jvc`，拿 OEM 遥控对准
接收头按键，日志应打出 `Received JVC: data=0x0000C578`（Vol+）。值与 §4 码表一致即双向
闭环，这是实施时的第一步验证（§6）。

### 3.2 重复帧差异（要知道的唯一协议差异）

OEM 遥控：首帧带 header，之后重复帧**无 header**（仅 16 位+尾脉冲），帧周期约 59 ms
（lirc CONST_LENGTH，gap 随 1 的个数变化）。

ESPHome：`repeat: N` 发 **N 个完整带头帧**（encode 每次都带 header）。接收端一般把每帧
当独立按键处理——音量类等价于"按了 N 下"，通常没问题；但不保证与"原生长按"手感完全
一致，实测确认（§7）。帧周期：ESPHome 帧长约 39.5 ms + 默认 `wait_time` 25 ms ≈ 64.5 ms，
接近 OEM 的 59 ms，默认值可用，追求接近可设 `wait_time: 20ms`。

`repeat` 写法：简写 `repeat: 2` 合法（自动展开 `{times: 2}`，`wait_time` 默认 25ms，
见 `remote_base/__init__.py:143 validate_repeat`）；全字段
`repeat: {times: 3, wait_time: 50ms}` 也已验证通过。

OEM 每次按键实测发 3 帧（1 带 header + 2 无头）。单帧通常足以触发；可靠性优先发 2–3 帧。

### 3.3 WT32-ETH01 引脚占用（**修正前对话答案**）

前段对话曾列占用为 16/23/18/0/1/3 —— **不完整**。`eth_wol` 走 IDF `esp_eth`，RMII 数据
脚虽不引出到排针但同样被占用（连选都没得选，勿用）：

| 占用 | 引脚 |
|---|---|
| RMII 固定 | 19(TXD0)、21(TX_EN)、22(TXD1)、25(RXD0)、26(RXD1)、27(CRS_DV) |
| MDIO/MDC | 18、23 |
| REFCLK in / PHY nRST | 0、16 |
| UART0 日志 | 1、3 |
| **排针上空闲双向** | **2**⚠(boot 需低/浮)、**4**✓推荐、**5**⚠、**12**⚠(MTDI 上电须低)、**14**、**15**⚠、**17**、**32**、**33** |
| 排针上仅输入 | **35**✓、36、39（无内部上拉；34 未引出） |

- **IR 发射 → GPIO4**：无 strapping 负担，RMT 可路由任意脚。
- **IR 接收 → GPIO35**：仅输入脚，VS1838 输出推挽不需要上拉。
- RMT 外设与 WiFi / esp_eth 无冲突（1 TX + 1 RX 只占 8 通道中的 2 个）。

来源：egnor 非官方指南 <https://raw.githubusercontent.com/egnor/wt32-eth01/main/README.md>。

### 3.4 硬件方案（最终：方案 B）

**最终（2026-12-09）**：GPIO4 → 1 kΩ → S8050 基极；发射极 GND；5V → 33 Ω →
TSAL6200 阳极，阴极 → 集电极。峰值 ≈ (5−1.3−0.2)/33 ≈ 105 mA，载波占空比 50%。

- 方案 A（GPIO4 → 150 Ω → LED → GND，峰值 ~13 mA）实测 1 cm 都偶发，弃用。
- 换 TSAL6200 本身不解决距离问题（瓶颈在载波，见 §3.5）；940 nm、±17° 半角、
  72 mW/sr 是标准遥控发射管参数，选型没问题。
- 未装 VS1838B 接收头：码表直接取自 lirc 录制，不需要现场学习。
- 5V 从独立 USB/适配器供；S8050 在 105 mA 下 Vce(sat) ≈ 0.1–0.2 V，基极 2.6 mA
  驱动下强制 β ≈ 40，仍在饱和区。
- TSAL6200 绝对最大：I_F 100 mA 连续、I_FM 200 mA @ t_p/T=0.5（100 µs）、
  P_tot 160 mW；105 mA @ 50% 载波占空比在规格内。

摆放：LED 固定在音响 IR 窗口前方（同柜直射），角度一次摆好即可。

### 3.5 ⚠ `transmit_raw` 默认无载波（2026-12-09 实测，根因）

`transmit_raw` 的 `carrier_frequency` 默认 **0 Hz**（本仓库 venv：`remote_base/__init__.py:1235`
的 RawAction schema `default="0Hz"`；`remote_transmitter_rmt.cpp:190` 在频率为 0 时
直接 `rmt_apply_carrier(channel, nullptr)`，不加载波）。

漏写时的现象：**只有贴到 10–15 cm 且对准才偶发成功**，其余距离完全无响应——因为
LED 发的是"解调后的包络"（直流脉冲），而 38 kHz 带通 + AGC 接收头只认 38 kHz 突发；
只有近到光强足以在接收头前端激起边沿瞬态时，才会被误当作信号。

加上 `carrier_frequency: 38kHz` 后，1–3 m 内效果与原装遥控器相当。要点：

- 载波频率必须与接收头匹配（JVC 用 38 kHz）；没有载波时再大的光强也没用。
- `carrier_duty_percent: 50%` 与 38 kHz 组合稳定。
- 这解释了"换 TSAL6200 无改善"：限制因素自始至终是调制，不是 LED 亮度。

## 4. RM-SUXP5R 完整码表（27 键，`data` 直接用这些值）

lirc 参数：bits 16、flags SPACE_ENC|NO_HEAD_REP|CONST_LENGTH、header 8519/4068、
one 637/1495、zero 637/410、ptrail 637、gap 46437、min_repeat 3。

高字节是"子地址"（0xC5 基本/传输、0xCD、0xF5 三组），不用管语义，原样填。

| 键 | data | 键 | data | 键 | data |
|---|---|---|---|---|---|
| KEY_VOLUMEUP | 0xC578 | KEY_PLAY | 0xC5BC | Dimmer | 0xCD4A |
| KEY_VOLUMEDOWN | 0xC5F8 | KEY_STOP | 0xCDC2 | Display | 0xC50E |
| AHB-Pro（静音） | 0xC5AE | Rev | 0xF560 | KEY_SLEEP | 0xC5C0 |
| KEY_AUX | 0xC57C | KEY_FASTFORWARD | 0xF5A0 | Prog | 0xCD56 |
| FM-AM | 0xC5DA | KEY_CANCEL | 0xF529 | Random | 0xCD4E |
| KEY_TAPE | 0xC5FC | Multi- | 0xF5C0 | KEY_AGAIN(Repeat) | 0xCDDA |
| KEY_EJECTCD | 0xCD22 | Multi+ | 0xF540 | SoundMD | 0xC51C |
| Set | 0xF589 | RDSMode | 0xF5C1 | AutoPRS | 0xC5EE |
| PTY-EON | 0xF5A1 | FMMode | 0xC55A | | |

⚠️ 码表里**没有独立 Power 键**。KEY_SLEEP 的 lirc 注释是 "Was: Sleep"——更像睡眠定时
而不是待机开关，此语义**未证实**（§7）。RM-SUXP5R 这类小遥控可能本来就没有电源键。

## 5. 最终配置（`remote-controller-wt32.yaml`）

发射端不再用 `transmit_jvc`（标称 525/1725/525 与 OEM 实测 637/1495/410 偏差 21%，
会在接收端容差边缘随机判废），改为 `transmit_raw` 原样重放 OEM 时序：1 个带头帧
（8519/4068）+ 2 个无头重复帧，帧间 ~20.4 ms，每次按键共 3 帧。

```yaml
remote_transmitter:
  - id: ir_tx
    pin: GPIO4
    carrier_duty_percent: 50%

button:
  - platform: template
    name: "JVC Volume Up"
    on_press:
      - remote_transmitter.transmit_raw:
          carrier_frequency: 38kHz      # ← 不能省，默认 0Hz = 无载波
          code: [8519, -4068, 637, -1495, ...]
```

要点：

- **`carrier_frequency: 38kHz` 不能省**（§3.5）；漏写时"只有 10–15 cm 且对准才偶发"。
- Vol+/−、AUX 的时序取自 `RM-SUXP5R.lircd.conf.testdata` 原始录制；POWER 用同一套
  OEM 时序合成 `0xC5E8`（录制码表本来就没有电源键，码值未经原机验证）。
- 顶层写了 `button:` 列表后，`<<: !include common/base.yaml` 的 restart 按钮不再存在
  （YAML merge 是覆盖不是拼接）；本配置一直如此，不是回归。
- `remote_transmitter` 未设 `non_blocking`，ESPHome 2026.6.x 会提示默认 true，属正常。

## 6. 实施记录（2026-12-06 ~ 2026-12-09，已完成）

1. ✅ 方案 A（GPIO4→150 Ω→LED→GND，~13 mA）实测 1 cm 都偶发 → 升级方案 B
   （S8050 + 33 Ω + 5V，~105 mA）→ 变成 10–15 cm，仍不达标。
2. ✅ 换 TSAL6200 → 现象不变（说明瓶颈不是 LED）。
3. ✅ 配置独立为 `remote-controller-wt32.yaml`（原 `gaming-pc-wol-button-wt32.yaml`
   退到 `retired/`），`transmit_raw` 重放 + `wol_button` 并存。
4. ✅ 2026-12-09 定位到 `transmit_raw` 默认 0 Hz 无载波（§3.5），四个按键补
   `carrier_frequency: 38kHz` 后烧录：1–3 m 内与原装遥控器效果相当。
5. ✅ `esphome config` 通过；AGENTS.md / README 已同步；提交入库。

## 7. 遗留问题

1. **POWER 键**：`0xC5E8` 是合成码（RM-SUXP5R 录制里没有电源键）。若实测无效，换码或
   接受"开关机用机身键"（另注意微型音响断电可能丢时钟/记忆）。
2. **KEY_SLEEP（0xC5C0）语义**未核实；当前配置未使用。
3. 换 LED / 电源 / 串联电阻后重测峰值电流与载波占空比；TSAL6200 上限
   I_F 100 mA 连续、I_FM 200 mA @ t_p/T=0.5。

## 8. 资料源

- lirc 码表（27 键）：`https://docs.rs/crate/cir/0.1.2/source/testdata/lircd_conf/jvc/RM-SUXP5R.lircd.conf`
- OEM 实测波形（rawir，位序验证用）：同名 `.testdata` 文件
- JVC 协议说明：`https://www.sbprojects.net/knowledge/ir/jvc.php`
- IRremoteESP8266 `encodeJVC`：`https://raw.githubusercontent.com/crankyoldgit/IRremoteESP8266/master/src/ir_JVC.cpp`
- WT32-ETH01 引脚：`https://raw.githubusercontent.com/egnor/wt32-eth01/main/README.md`
- ESPHome JVC 实现（本仓库 venv）：`.venv/lib/python3.11/site-packages/esphome/components/remote_base/jvc_protocol.cpp`
- ESPHome RawAction 默认 0 Hz（本仓库 venv）：`remote_base/__init__.py:1235`、
  `remote_transmitter/remote_transmitter_rmt.cpp:190`
- TSAL6200 数据手册（Vishay Doc 81010）：<https://www.vishay.com/docs/81010/tsal6200.pdf>
