# my-esphome

家庭自用 ESPHome 配置集。

## 内容

- **六路电量表**：`powermeter-belling-bl0906-community.yaml` — ESP32 直连 BL0906
  计量芯片（UART，19200 8N1），配 `custom/bl0906_community` 自写驱动组件；
  硬件接线、调试与校准约定见 `AGENTS.md`。
- **电池供电天气站**：`weatherstation_{gongzuojian,livingroom,zhuwo}_battery.yaml` —
  ESP-12F 载板（AHT20/BMP280/BME280 + 可选 PMS5003），1×18650 电池，5–15 min
  深睡采样，USB 插入时保持在线。硬件设计（载板、外壳、PCB）见
  [`docs/weatherstation-battery.md`](docs/weatherstation-battery.md) 与
  [`hardware/`](hardware/README.md)。
- **WoL 开机 + 音响红外**：`remote-controller-wt32.yaml` — 同一块 WT32-ETH01
  （WiFi 接入 HA，网口只发 Wake-on-LAN 魔术包）既唤醒游戏 PC，又用 GPIO4 驱动
  TSAL6200 发送 JVC UX-P5 红外按键，配 `custom/eth_wol` + `custom/wol_button`；
  原 `gaming-pc-wol-button-wt32.yaml` 已退到 `retired/`。
- **BLE 网关**：`ble-gateway.yaml` — 单块 ESP32 只开 BLE 扫描，一并采集客厅
  小米体重秤 V2、LYWSD02 温湿度钟和 MJYD02YL-A 蓝牙夜灯（夜灯广播加密，
  需根 secrets 提供 MAC + bindkey）。原独立配置退到 `retired/`。
- **已退役配置**：统一移入 `retired/`；不能直接 `esphome` 编译，仅作参考。
- **硬件工程**：`hardware/`（嘉立创 EDA Pro 载板工程快照 + 3D 打印外壳）。

## 环境与常用命令

仓库自带虚拟环境（Pipfile），不要依赖全局 Python：

```bash
pipenv install
.venv/bin/esphome config   powermeter-belling-bl0906-community.yaml   # 校验
.venv/bin/esphome compile  powermeter-belling-bl0906-community.yaml   # 编译
.venv/bin/esphome run      powermeter-belling-bl0906-community.yaml   # 烧录
.venv/bin/esphome logs     powermeter-belling-bl0906-community.yaml --device <ip>
```

## 说明

- 两个 `secrets.yaml`（根目录、`common/`）都不入库；仓库里只有
  `common/secrets.yaml.example` 示例。根目录 `secrets.yaml` 目前只有
  `gaming_pc_mac_addr`（WoL 按钮用），WiFi/MQTT 密钥在 `common/secrets.yaml`
  （被 `common/base.yaml` 等共用配置经由同目录 secrets 解析），新增密钥要先
  放进引用文件所在目录能找到的那个 `secrets.yaml`。
- 共用配置在 `common/`：`base.yaml`（WiFi+AP+captive_portal+API+OTA，
  用于常供电设备）、`base_battery.yaml`（无 captive_portal，用于电池深睡
  设备）、`mqtt.yaml`（历史遗留的 Domoticz 桥接，已无在用配置引用）。
- 传感器片段复用及更多仓库约定见 [`AGENTS.md`](AGENTS.md)。

## License

MIT
