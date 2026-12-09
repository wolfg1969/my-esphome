# AGENTS.md

本仓库是家庭环境使用的 ESPHome 配置集合，包含多个 ESP32/ESP8266 设备，
`custom/` 下的自写组件（BL0906 多路电量表驱动、以太网 Wake-on-LAN），以及
`hardware/` 下的嘉立创 EDA 硬件工程。设备清单和使用说明见 README.md。

## 仓库布局

```
common/                  共用配置：base.yaml（WiFi+API+OTA，常供电）、
                         base_battery.yaml（电池深睡版，无 captive_portal）、
                         mqtt.yaml（Domoticz 桥接，历史遗留已弃用）、secrets.yaml.example
custom/
  bl0906_community/      BL0906 六路电量表驱动（社区版社区组件）
  eth_wol/               直接驱动 LAN8720 发原始二层帧的 WOL 组件（WT32-ETH01）
  wol_button/            button 平台：发送 WoL 魔术包
docs/
  weatherstation-battery.md   三台锂电池天气站完整设计文档（权威）
hardware/
  室内天气站/            载板 EasyEDA Pro 工程快照（.eprj3，文本可 diff）
  enclosure/             外壳 OpenSCAD 模型 + STL + 装配说明
scripts/
  sync-lceda-project.sh  从 LCEDA 工程库同步硬件快照到 hardware/
  test_bl0906_serial_data.py  PC 侧直连串口验证 BL0906 协议
weatherstation/          天气站传感器片段（living_room_ble/ 仍在用，其余已退役）
weatherstation_battery/  电池天气站共用片段（power/sensors/pms）
retired/                 已退役配置，不移回根目录，不参与编译验证
secrets.yaml             根目录密钥（gaming_pc_mac_addr；不入库）
```

## 环境与常用命令

使用仓库内虚拟环境（Pipfile），不要依赖全局 Python：

```bash
.venv/bin/esphome config   <config.yaml>    # 校验（注意：config 通过 ≠ 能编译）
.venv/bin/esphome compile  <config.yaml>    # 编译（lambda 里的 id() 编译期才解析）
.venv/bin/esphome run      <config.yaml>
.venv/bin/esphome logs     <config.yaml> --device <ip>
```

烧录前确认没有其他 `esphome` 进程占用 `/dev/ttyUSB0`。

**secrets 解析规则**：`!secret` 只在引用它的文件所在目录及其父目录链上找
`secrets.yaml`，不会自动回退到 `common/secrets.yaml`；`common/` 下的 include
由 `common/secrets.yaml` 提供，其他位置的 `!secret` 必须保证自己所在目录链上
存在 secrets.yaml。两个 secrets.yaml 都不入库（.gitignore 排除 `**/secrets.yaml`），
仓库里只有 `common/secrets.yaml.example` 模板。

- 根目录 `secrets.yaml`：`gaming_pc_mac_addr` + BLE MAC/bindkey
  （`airburg_emo_plus_bt_mac`、`lywsd02_bt_mac`、`scale_bt_mac`、
  `mjyd02yla_bt_mac`、`mjyd02yla_bind_key`）。根目录 YAML（如 `ble-gateway.yaml`）
  里的 `!secret` 只能找到它。
- `common/secrets.yaml`：`wifi_ssid`/`wifi_password`/`mqtt_broker`/
  `gaming_pc_mac_addr`。

## 在用配置验证状态（2026-12-09）

| 文件 | `esphome config` | 说明 |
|---|---|---|
| powermeter-belling-bl0906-community.yaml | 通过 | 六路电量表，`custom/bl0906_community` |
| remote-controller-wt32.yaml | 通过 | WT32-ETH01 + `custom/eth_wol` + `custom/wol_button` + JVC 红外（raw 重放） |
| weatherstation_gongzuojian_battery.yaml | 通过 | 电池天气站·工作间（AHT20+BMP280） |
| weatherstation_livingroom_battery.yaml | 通过 | 电池天气站·客厅（BME280+PMS5003） |
| weatherstation_zhuwo_battery.yaml | 通过 | 电池天气站·主卧（AHT20+BMP280+PMS5003） |
| powermeter-pzem004t.yaml | 通过 | ESP8266 + Modbus RTU（PZEM-004T，在用） |
| ble-gateway.yaml | 未验证 | 合并体重秤+LYWSD02+MJYD02YL-A 夜灯（按用户要求跳过校验） |

## BL0906 硬件约定

- BL0906 板由 HLK-PM03 隔离 AC-DC 供电，**市电侧危险**；改线、测量、插拔前先断电。
- ESP32 与 BL0906 必须共地。
- 测试用 ESP32 开发板通过 USB 供电，不接 BL0906 板的 3.3V（除非最终板明确由 H1.2 供电）。
- 信号方向：
  - ESP32 `GPIO26` (TX) → BL0906 RX/SDI (H1.3)
  - ESP32 `GPIO25` (RX) ← BL0906 TX/SDO (H1.4)
- 不要用 `GPIO1/GPIO3`：它们是 UART0，被日志和 USB 串口占用。
- UART：19200 8N1。
- 板上 12P CT 接口 CN1（`DB2ERC-2.54-12P`）的通道顺序与固件通道号**相反**：
  ch1=11/12、ch2=9/10、ch3=7/8、ch4=5/6、ch5=3/4、ch6=1/2。
  每通道输入：CN1 脚 → 5.1Ω 到 GND（burden）+ 1kΩ 串联到 BL0906 的 IP/IN。
- `GPIO25` 配置 `INPUT_PULLUP`；应用笔记要求 UART 模式 RX/TX 外部上拉，最终板建议各加 10kΩ 到 3.3V。
- 杜邦线必须插紧；线松时 RX 悬空，只会收到 TX 串扰，不会收到 BL0906 回复。

## 电流互感器（CT）接入

- CT 测的是窗口内所有导体电流的矢量和，**一次只能套一根线**。
- 火线或零线都可以；**不能火线、零线一起套**。正常负载下两者电流大小相等、方向相反，
  一起套会互相抵消，读数接近 0（此时读到的是漏电流）。
- 不要套地线，也不要套整根护套线（里面 L+N 一起）。
- 接入状态（2026-10-29）：ch1–ch5 已接 CT；ch6 的 R21/R22（5.1Ω burden）未装配，输入已在 CN1 侧短接到 GND 作停用处理。以后启用 ch6：先拆短接、补 R21/R22，再接 CT。
- 其余注意事项：
  - 推荐套火线：零线可能被子回路共用，套零线会测到其他回路的电流。
  - 只能套零线时：确认该零线只属于这一路；功率方向可能反，装好后检查 `Power_N` 符号。
  - CT 有 P1/P2 或圆点极性标记；一次电流从 P1 流向 P2 时二次侧输出正方向。
  - `Power_N` 为负时翻转 CT，或交换二次侧两根线；板载 CT 只能在软件里取反，能量累计要小心。
  - `Current_N` 是有效值，不受方向影响；方向只影响功率/电量。
  - 一次线只穿一圈；多绕一圈读数按圈数放大，需要重新标定。
  - 开合式 CT 必须完全闭合、卡紧、导线居中；缝隙会让读数偏低。
  - CT 二次侧不能开路：带电时二次侧必须接着 burden 电阻；可拆 CT 先确认板上 burden 已接好再套线。
  - 六路 CT 优先各套各自回路的火线，不要六路套同一根。
- 市电危险：接线、改线前断电。

## BL0906 驱动架构（custom/bl0906_community）

- 非阻塞：`update()` 只启动一轮读取，`loop()` 状态机分步执行（IDLE/SEND/WAIT）。
- 每条寄存器：发送 `0x35 + 地址`，等待 4 字节 `L / M / H / SUM`。
- 协议校验：`(地址 + L + M + H) ^ 0xFF`；功率/总功率为有符号 24 位，电流/电压/电量为无符号 24 位。
- 只读取 YAML 中配置了传感器的寄存器（未配置的 5/6 通道不轮询，省一轮 150ms）。
- 关键参数：单条超时 150ms；正常帧间隔 2ms；失败重同步 60ms；每条最多重试 2 次。
- **不要恢复阻塞式 `read_array`**；不要在读完回复后立刻发下一条命令。
- 解析必须用逐字节滑动窗口，只接受校验和匹配的 4 字节帧；不要“凑够 4 字节就信”。
- 失败时先重试同一条寄存器，排空 RX 后再重发。
- GPIO18 为活动 LED：整轮轮询期间熄灭，收到有效帧常亮（`activity_pin`，`inverted: true`）；
  连续两轮无有效帧则熄灭。
- YAML 侧 `Energy_*`/`Energy_sum` 必须显式 `state_class: total_increasing` 并加
  `filters: [- filter_out: 0.0]`（社区组件默认 `total`，且瞬时 0 读数会让 HA 误判换表）。

## 调试流程

1. 抓完整一轮日志（30s 更新周期），不要只看开头几行。
2. 按日志分类：
   - 完全没有 `0xXX = ...` → 读路径不通。
   - `Checksum mismatch` 与 `Timeout` 交替 → 回复迟到/错位。
   - `Timeout ... available=0` → 注意：消费型滑动窗口下不能证明没信号。
   - `rx_bytes=0` → 真的没收到字节。
   - `rx_bytes>0` 且 `last=` 是命令地址字节的移位 → TX 串扰，RX 没被 BL0906 驱动。
   - `last=00 FF ...` → 悬空/噪声。
3. 需要时加字节计数/最后字节诊断；每次发送前清空窗口。
4. 连接层验证：断电测通断、共地、3.3V；回环测试（短接 GPIO26/GPIO25，期望 `rx_bytes=2` 且 `last` 中出现 `35 XX`）；
   也可在 PC 上直连 `scripts/test_bl0906_serial_data.py` 排除 ESP32 因素。
5. 修改后先 `esphome compile` 通过，再让用户烧录验证。
6. 验证标准：所有配置寄存器各出现一次 `0xXX = ...`，无 W 警告。

## 正常空载读数参考

- 频率约 50Hz，电压约 220–230V，温度约 17–20°C。
- 无负载时 `Power_*` / `Energy_*` 约 0。
- 六路电流可能有 0.02–0.04A 的空载噪声底，不是故障。
- 无负载时 `Power_1..6` 可能为 0，但 `Power_sum` 可能显示 1–2W：单路 WATT 寄存器受
  `WA_CREEP`（默认 0x04C，本项目 CT 参数下约 0.89W）防潜动清零，而总功率寄存器 0x2C
  汇总的是清零前的亚阈值噪声。`Power_sum` **不是**六路显示的算术和；能量寄存器仍为 0，
  不会虚计电量。例：空载 0x2C=0x15=21，按 `PREF×16` 换算约 1.96W。
- 空载电流明显高于 0.02–0.04A 时，先查该路 5.1Ω burden 是否装配。缺 burden 时输入浮空，
  接 CT 后可能读到 127A 级的假电流（见下文“现场状态与已知偏差”）。

## 现场状态与已知偏差（2026-10-29）

- 缺 burden 的通道接 CT 时输入近似开路：曾出现 `Current_6` 127A、`Power_6` -15558W，
  `Total_Power` 被 `WATT_SUM` 带到 +15558W。短接后 `Current_6` 0.033A，与其他空载通道一致；
  R23/R24（1k）复测仍为 1k，芯片输入未受损。
- 未启用软件校准：`setup()` 里的 `Bias_correction` / `gain_correction` 仍全部注释。
- 与商用插座电量计对比：功率稳定偏高约 **3.7%**（968 vs 927–939W；1629 vs 1570W），
  电压准确（220.9 vs 221.5V，-0.27%），两种负载比例一致，倾向 CT 比值容差，暂不校准。
  `Energy_*` 同比偏高约 3.7%，与电费对账时注意。
- 以后校准需要可信基准（万用表 + 钳形表，或已知阻值负载），分别校 `WATTGN`（功率/电量）
  和 `RMSGN`（电流）。当前是读数偏高、增益为负，现有 `gain_correction()` 的
  `data.h = 0xFF` 恰好适用于负增益。

## BL0906 电流校正

### 先判断要不要校

- 出厂增益误差 <1%；外围器件 1% 时系统误差 <2%。明显超出这个范围才考虑校正。
- 先排除误判：
  - 参考表在 0.15A 左右小电流下的准确度；LED 灯泡电流非正弦，非真有效值的表会读偏。
  - 空载偏置：该通道空载有 0.02–0.04A 底数，负载读数里包含它。
  - 对比 `Power_N`：功率也同比例偏低更像 CT/增益问题；只有电流偏低更像参考表或波形问题。
- 建议用 1–2kW 纯阻性负载（电热丝/白炽灯）复核；阻性负载下差 <2% 就不要按 LED 灯泡的数据校正。

### 寄存器

| 寄存器 | 位宽/符号 | 地址（通道 1–6） | 公式 |
|---|---|---|---|
| `RMSGN[N]` | 16 位有符号 | 0x6D/0x6E/0x6F/0x70/0x73/0x74 | `I_corr = I_raw × (1 + RMSGN/65536)` |
| `RMSOS[N]` | 24 位有符号 | 0x78/0x79/0x7A/0x7B/0x7E/0x7F | `I_corr² = I_raw² + RMSOS×256` |
| `WATTGN[N]` | 16 位有符号 | 0xB7/0xB8/0xB9/0xBA/0xBD/0xBE | 功率增益，单独校 |

- 写入前 `0x9E=0x5555`，写完 `0x9E=0x0000`；`setup()` 已包含这两步。
- 电流校正只影响 `Current_N`；`Power_N`/`Energy_N` 走 `WATTGN`，要单独校。
- 功率可用同样的标准负载法：`gain_correction(BL0906_WATTGN_1, P_raw, P_ref, BL0906_Kp)`；
  阻性负载可参考 `P=V×I`，LED 有功率因数，不能直接用 `V×I`。

### 步骤

1. 确认负载接在哪一路（看哪个 `Current_N` 明显上升）。
2. 关负载，记录该通道稳定空载 `I0`；确认 `RMSGN`/`RMSOS` 为 0
   （默认值；写过就先写 0 或断电重启）。
3. 开负载，记录 BL0906 `I_raw` 和参考表 `I_ref`。
4. 计算：

   ```
   I1 = sqrt(I_raw² − I0²)
   RMSGN = (I_ref/I1 − 1) × 65536
   ```

   例：`I0=0` → `RMSGN=9089 (0x2381)`；`I0=0.0196` → `9865 (0x2689)`；
   `I0=0.0365` → `11887 (0x2E6F)`。必须用**该通道**的 `I0`。
5. 在 `setup()` 的 `USR_WRPROT_Witable` 和 `USR_WRPROT_Onlyread` 之间启用：

   ```cpp
   Bias_correction(BL0906_RMSOS_1, I0, 0);
   gain_correction(BL0906_RMSGN_1, I1, I_ref, BL0906_ki);
   ```

6. 编译烧录；空载应接近 0，带载应接近 `I_ref`；再用 >1A 的第二个点复核线性。
7. 如果空载还有一点底数，按复测值微调一次 `RMSOS`。

### 代码注意

- `gain_correction()` 无条件写 `data.h = 0xFF`。读数偏低时 `RMSGN` 为正，
  若芯片按 24 位有符号解释会变成负数；应改成
  `data.h = (value < 0) ? 0xFF : 0x00;`。
- `Bias_correction()` 在 `value >= 0` 时没有给 `data.h` 赋值；建议统一为
  `data.h = (value >> 16) & 0xFF;`。
- `Bias_correction()` 里的 `ESP_LOGW` 会让启动日志出现 W；启用时改成 `ESP_LOGI`/`ESP_LOGD`。
- 启用后校正值由 `setup()` 每次上电写入；改了 `BL0906_IREF` 或 CT/burden 后要重新标定。

## 电量实体迁移到新设备（HA 统计校准）

换 ESP32（MAC 变）、换 BL0906 或旧设备退役后，新实体在 HA 里是全新的：
`state_class: total_increasing` 会把新实体第一次出现的读数当作零点，长期统计的
`sum` 从 0 开始，旧表的累计量不会自动带过来。只要仪表盘总量连续，用 HA 的
统计校准（Adjust sum），不要给原始计数器加固定 offset。

### 前提与事实

- 电量读数是 BL0906 芯片内的 `CF_N_CNT` / `CF_SUM_CNT`，不是旧固件保存的值。
  同一块 BL0906 不断电，换 ESP32/重烧固件读到的还是同一个累计值；芯片断电则清零。
- `CF_CNT` 是 24 位无符号：单路满量程约 3739.85 kWh，`Energy_sum` 约 59837.65 kWh。
  单路一天 10 kWh 时约一年回绕一次。回绕和掉电清零在数值上不可区分。
- 新旧驱动的换算系数一致（内置 `BL0906_CF` 与社区 `BL0906_CF_SUM_REF` 同式），
  同芯片切换固件不会出现量级跳变。
- 社区组件 `custom/bl0906_community/sensor.py` 的 `Energy_*` 默认 `state_class: total`；
  每个 `Energy_*`/`Energy_sum` 必须显式写 `total_increasing`，不要删。
- HA 的 `total_increasing`：新实体第一次记录时以当时读数为零点，`sum` 从 0 开始；
  下降超过 10% 视为换表/清零（零点按 0 计，`sum` 继续累加），下降 ≤10% 按负增量
  处理（`sum` 会往回掉）。**不要**用常量 offset 的模板传感器直接做 Energy 源。
- 同一块 ESP32 + 逐字相同的实体名时，HA 的 entity unique_id 不变（ESPHome 用
  MAC + 域 + object_id），会直接复用旧实体，这种情况不需要下面的校准。

### 操作

1. 旧设备先停更，并从 Energy Dashboard 移除它的源，避免切换期双计。
2. 记录旧实体**最新长期统计行的 `sum`**（不是 `state`；掉电/回绕过的话 state 会比
   sum 小），并记下切换时间 T。
3. 新实体上线后等第一条长期统计（最多约一个整点）。
4. HA → 设置 → 开发者工具 → 统计，找到新实体，点右侧 **Adjust sum**。
5. 时间选 T（或新实体第一条统计的时间），把该点的累计 `sum` 调到旧表的 `sum`：
   对话框填增量时填 `+旧sum`，填目标值时直接填旧 `sum`。
6. Energy Dashboard 只保留新实体作为该回路的源。

脚本化可用 `recorder.adjust_statistics` 服务（字段按 HA 版本：
`statistic_id`/`entity_id` + `start_time` + `adjustment`）。

### 验证

- 新实体最新 `sum − 旧sum` ≈ 切换后的实际用电量。
- 人为重启/断电 BL0906 一次，`sum` 不应下降；`state` 归零或回绕是正常的。
- 分路 `Energy_1..4` 如果要继承，各自单独 adjust；不要假设分路之和等于总表
  （`CF_SUM_CNT` 是芯片内部汇总，不是 ESPHome 侧把四路相加）。

### 注意

- 操作前备份 `home-assistant_v2.db`；不要用 SQL 改单行，官方 adjust 会同步后续行。
- 只调一次；新旧设备有重叠记录时选对 T，否则重叠期双计。
- adjust 按数据库存储单位计算，能量是 kWh，不做换算。
- 旧实体 unique_id 若是旧版 ESPHome 的"设备名开头"格式，新固件会生成新实体；
  这正是本方案的适用场景，不要试图靠同名让 HA 复用。

## 电池天气站（weatherstation_*_battery.yaml + common/base_battery.yaml）

三台共用一块 80×60 载板（见 `hardware/室内天气站/`）和一种打印外壳
（`hardware/enclosure/`）；硬件完整设计、PCB/外壳细节、BOM、验证清单见
**`docs/weatherstation-battery.md`（权威文档，1098 行）**，此处只记固件侧约定。

### 机队与节奏

| 位置 | 设备名 | 传感器 | 睡眠/气候 | PMS | battery_cal |
|---|---|---|---|---|---|
| 工作间 | weatherstation-gongzuojian | AHT20 0x38 + BMP280 0x76 | 15min | 无 | 0.9787 |
| 客厅 | weatherstation-livingroom | BME280 0x76 + PMS5003 | 5min | 60min、23:00–07:00 停、第 1/每 12 次唤醒 | 0.9709 |
| 主卧 | weatherstation-zhuwo | AHT20 + BMP280 + PMS5003 | 10min | 60min、夜间停、第 1/每 6 次唤醒 | 0.9865 |

### 固件约定

- 数据后端统一走 **HA 原生 API**（不再用 MQTT/Domoticz）；传感器/设备名沿用旧
  NodeMCU 的名字，换板后 entity_id 保持不变（但 HA 按 MAC 识别，见下）。
- `common/base_battery.yaml` 不带 `captive_portal`（电池节点 WiFi 失败时不能开 AP
  耗电）；`wifi/api: reboot_timeout: 0s`；`fast_connect: true`。
- 所有传感器 `update_interval: never`，由脚本 `component.update` 显式触发；
  深睡醒后延时 400ms 覆盖 AHT20（80ms）/BMP280（76ms）/BME280（113ms）首读。
- `sensor: !include` 每个传感器片段必须是独立 mapping 文件（`- !include` 的约束），
  所以拆成 `battery.yaml`/`battery_percent.yaml`/`aht20.yaml`/…
- **`measure_pms` 等脚本写在房间顶层 YAML 的 `script:` 里**，不放共享片段：
  两个文件都定义 `script:` 时，`<<:` 合并会让顶层显式键覆盖 include 里的，脚本会丢。
- **`interval` 必须写 `startup_delay`**：ESPHome 的 interval 首次触发落在启动后
  0–5 s 内随机位置，不写时电池节点每次唤醒会被 interval 再采一次。
- ESP8266 ADC 固定 0–1 V，不能写 `attenuation`；电池分压比 5.7，再乘单板校准
  `battery_cal`（顶层 `substitutions:`；换 ESP 模块/分压电阻后必须重测：拔 USB，
  `battery_cal = 万用表 OUT+ 电压 / HA 读数`）。
- 主卧 `measure_climate` 先 `component.update: wifi_signal_db` 再等 `api.connected`
  （bae7b65 加的 WiFi RSSI 上报）。
- PMS5003：5 V 器件（TPS61023 升压，GPIO15 使能），UART 9600 `update_interval: 0s`
  主动连续模式（被动模式在深睡唤醒后等不到测量）；原始通道 `internal: true` 避开
  预热垃圾值，稳定后一次性 copy 到 PM2.5/PM10 template。
- **深睡会清空 template 状态**：客厅把上次 PM 值 + magic 写进 RTC user memory
  （block 1/2/3，block 0 是 boot_count），`on_boot` 取回先发布，每次唤醒 HA 都有值。
- 夜间停依赖 SNTP（ntp.aliyun.com），同步失败按非夜间处理照常采样。
- 低电（<3.50 V）且 USB 不在：跳过 PMS，睡 30min。
- USB 插入：GPIO14 检测 + `deep_sleep.prevent`；拔出时二次复查再
  `deep_sleep.enter`（`deep_sleep.enter` 会绕过 `prevent`）。
- **换板/H.A. 迁移**：HA 按 MAC 建 device entry，同名不会复用旧设备——先断电删旧
  HA 条目，再让新板（USB 供电常在线）自动发现，否则同名两台并抢 mDNS。

## WT32-ETH01 遥控中枢（remote-controller-wt32.yaml + custom/）

一块 WT32-ETH01 两职：WoL 唤醒游戏 PC + JVC UX-P5 音响红外遥控（2026-12-09 起；
原 `gaming-pc-wol-button-wt32.yaml` 已退到 `retired/`）。

- WT32-ETH01（LAN8720，ESP32 + 以太网 PHY）：WiFi 接入 HA，网口**只发 WoL 帧**。
- `custom/eth_wol`：绕开 ESPHome `ethernet:` 组件（与 `wifi:` 互斥且要求配网），
  用 ESP-IDF `esp_eth` 拉起 EMAC+PHY 收发原始二层帧，不建 netif、不配 IP。
  依赖 `network` 组件（IDF 默认事件循环）。
- **`power_pin: GPIO16` 必须配置**：WT32-ETH01 的 LAN8720 nRST 接 GPIO16，
  不写这行 PHY 一直被按在复位里，MDIO 全地址不应答（0/1/auto 全部 init 失败）。
- `clk_mode: GPIO0_IN`（外部 50MHz 进 GPIO0，WiFi 共存唯一稳妥接法）；
  `phy_addr: auto`（实际在 1）。mdc=GPIO23、mdio=GPIO18。
- 显式 `framework: esp-idf`（esp_eth API 行为最可控）。
- `custom/wol_button`（button 平台）：`target_mac_address: !secret gaming_pc_mac_addr`、
  `port: 9`；MAC 在根目录 `secrets.yaml`。不发包时网口保持静默。
- 红外：`remote_transmitter` pin **GPIO4**、`carrier_duty_percent: 50%`；JVC UX-P5
  按键用 `transmit_raw` 重放 RM-SUXP5R 实测时序（header 8519/4068、one 637/1495、
  zero 637/410，1 个带头帧 + 2 个无头重复帧，帧间 ~20.4 ms）。ESPHome
  `transmit_jvc` 标称 525/1725/525 与实测偏差 21%，不要用。
- ⚠ **`transmit_raw` 必须显式写 `carrier_frequency: 38kHz`**：该字段默认 **0 Hz**
  （`remote_base/__init__.py` 中 RawAction schema 的 `default="0Hz"`；频率为 0 时
  `remote_transmitter_rmt.cpp` 直接 `rmt_apply_carrier(nullptr)`，不加载波）。
  漏写时 LED 发的是直流脉冲，38 kHz 带通接收头不响应——实测只有贴到 10–15 cm
  且对准才偶发成功。加 38 kHz 后 1–3 m 与原装遥控器效果相当。
- 红外硬件（方案 B）：GPIO4 →1 kΩ→ S8050 基极，发射极 GND；5 V →33 Ω→ TSAL6200
  阳极，阴极 → 集电极，峰值 ≈ (5−1.3−0.2)/33 ≈ 105 mA。方案 A（GPIO4→150 Ω→LED→GND，
  ~13 mA）实测 1 cm 都偶发，已弃用。TSAL6200：940 nm、±17°、I_F 100 mA 连续 /
  I_FM 200 mA @ t_p/T=0.5（100 µs），105 mA @ 50% 载波占空比在规格内。

## 其他 ESPHome 配置

### powermeter-pzem004t.yaml（在用）

- ESP8266 `nodemcuv2` + Modbus RTU；UART0：GPIO1/GPIO3，9600；
  `logger.baud_rate: 0` 关串口日志把 UART0 让给 Modbus。
- 寄存器：电压 0x0000（×0.1）、电流 0x0001（32 位，×0.001）、功率 0x0003（32 位，
  ×0.1）、电量 0x0005（32 位，Wh）、频率 0x0007（×0.1）、功率因数 0x0008（×0.01）；
  32 位用 `U_DWORD_R`（字序反转）。复位电量是 PZEM 私有帧 `01 42 a8 00`，
  `write_lambda` 返回 `false` 阻止默认 Modbus 帧。

### ble-gateway.yaml

- ESP32 `lolin32_lite`（沿用 LYWSD02 那块板），ESP-IDF，一个 `esp32_ble_tracker:`
  被动扫描三台 BLE 设备：小米体重秤 V2（`xiaomi_miscale`）、LYWSD02
  （`xiaomi_lywsd02`）、MJYD02YL-A 蓝牙夜灯（`xiaomi_mjyd02yla`）。
- `xiaomi_ble` 全部是被动听广播、不配对；夜灯广播加密，必须给 32 位 bindkey
  （根 secrets `mjyd02yla_bt_mac` + `mjyd02yla_bind_key`），否则解不出数据。
- 其余是移植过来的原逻辑：LYWSD02 NaN 用 lambda 过滤不上报；体重秤
  `clear_impedance` + `force_update` + "距上次 ≥3 秒才算新称重" 的
  `Last Weighing Time`（HA 时间生成 RFC3339）。

## retired/ 目录约定

`retired/` 里的配置**不参与编译验证**，仅作参考；包含旧 NodeMCU 天气站全家
（`weatherstation_*.yaml` + `weatherstation/` 房间软链接目录结构）、
`powermeter.yaml`（LT518+MQTT/Domoticz）、`gasmeter.yaml`、`pc-switch.yaml`、
`bluetooth-gateway.yaml`、`airburg-emo-plus.yaml`、`apds9960.yaml`、
`scale_livingroom_ble.yaml`、`weatherstation_livingroom_ble.yaml`
（后两者已并入根目录 `ble-gateway.yaml`）、
`gaming-pc-wol-button-wt32.yaml`（并入 `remote-controller-wt32.yaml`）、
`custom/LT518.h`、旧 `sensors/`/`automations/` 片段。

- 文件内的 `!include common/base.yaml` 等是**相对路径**，移动后无法解析；
  重新启用前先移回根目录（或改写成 `../common/...`）。
- `retired/weatherstation/<room>/sensors|automations/*.yaml` 是软链接，
  一律指向 `retired/sensors/`、`retired/automations/` 下的同名文件
  （`../../../` 从房间目录上三层正好落在 retired/ 根），目标存在、没有悬空链接；
  复查用 `find retired/ -type l ! -exec test -e {} \; -print`，
  软链接文件本身 `find -type f` 看不到。
- 旧 LT518 电表 `powermeter.yaml`：ESP8266 + 4800 (`U_DWORD`)，Modbus 地址 0x1、
  30s 更新，holding 寄存器 0x0048–0x004D（电压/电流/功率/电量 kWh/PF/CO2），
  复位帧 `01 4A 53 59 03 85 98`，Domoticz idx 94。
- retired 内 `weatherstation_zhuwo.yaml` 用 D0/GPIO16 控制 PMS 电源 — 新载板
  GPIO16 已接 RST（深睡唤醒），**不能**沿用该引脚方案（见电池天气站文档）。

## 硬件工程（hardware/）

- `hardware/README.md`：EasyEDA Pro 工程快照工作流。**不要直接手改快照**，
  在 LCEDA 里改，然后 `scripts/sync-lceda-project.sh 室内天气站` 同步进来，
  提交前看 `git diff`。
- `.eprj3` 是逐行 JSON（`type` 字段区分记录），`.gitattributes` 按文本 LF diff。
- `hardware/enclosure/`：OpenSCAD 参数化外壳（`weatherstation-box.scad`，
  `part="base"|"lid"|...`），重新生成命令见 `hardware/enclosure/README.md`；
  嘉立创打印（`lid` 免费档、`base` 超最小边 50mm 需 FDM 自打或付费）。
- PCB 约束要点（详见 docs §7/§10.2）：ESP-12F 天线净空（天线区禁铺铜禁走线）、
  载板 80×60、4×M2.5；工程里 `.easyeda/snapshots/` 有改动前快照（不入库）。

## 其他约定

- `common/secrets.yaml` 与根 `secrets.yaml` 含 WiFi 凭据，不要输出、不要提交内容。
- `common/base.yaml` / `common/base_battery.yaml` 被多台设备共用，修改前确认影响范围。
- `docs/weatherstation-battery.md` 是电池天气站的**权威设计文档**；改动硬件方案
  先更新它，固件/PCB 落地时同步状态行。
- 未经用户明确要求不要 commit/push。
