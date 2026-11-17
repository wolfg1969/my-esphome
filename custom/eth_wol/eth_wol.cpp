#include "eth_wol.h"

#include <cstdio>

#include "esphome/core/log.h"

#if defined(USE_ESP32)

#include "esp_err.h"
#include "esp_event.h"
#include "esp_mac.h"
#include "esp_netif.h"

#include "esp_eth.h"
#include "esp_eth_driver.h"
#include "esp_eth_mac.h"
#include "esp_eth_mac_esp.h"
#include "esp_eth_phy.h"

#endif  // USE_ESP32

namespace eth_wol {

static const char *const TAG = "eth_wol";

// 6 字节 0xFF 同步流 + 目标 MAC 重复 16 次
static constexpr size_t WOL_PAYLOAD_LEN = 6 + 6 * 16;
static constexpr size_t FRAME_BUFFER_LEN = 14 + 20 + 8 + WOL_PAYLOAD_LEN;

EthWol *EthWol::global_instance = nullptr;

EthWol::EthWol() { EthWol::global_instance = this; }

float EthWol::get_setup_priority() const {
  // 等 network / wifi 起来（它们创建 IDF 默认事件循环）之后再装 esp_eth
  return esphome::setup_priority::AFTER_WIFI;
}

void EthWol::setup() {
  if (!this->init_driver_())
    this->mark_failed();
}

/// 记下失败步骤，dump_config 里会打出来，贴日志时一定看得到
void EthWol::record_failure_(const char *step, int err) {
  if (err != 0)
    std::snprintf(this->init_failure_, sizeof(this->init_failure_), "%s: %s", step, esp_err_to_name((esp_err_t) err));
  else
    std::snprintf(this->init_failure_, sizeof(this->init_failure_), "%s", step);
}

bool EthWol::init_driver_() {
#if defined(USE_ESP32)
  // 幂等：network 组件可能已经建好了；重复调用只会返回 ESP_ERR_INVALID_STATE
  esp_netif_init();
  esp_event_loop_create_default();

  eth_mac_config_t mac_config = ETH_MAC_DEFAULT_CONFIG();
  eth_phy_config_t phy_config = ETH_PHY_DEFAULT_CONFIG();
  phy_config.phy_addr = this->phy_addr_;
  phy_config.reset_gpio_num = this->power_pin_;

  eth_esp32_emac_config_t emac_config = ETH_ESP32_EMAC_DEFAULT_CONFIG();
  emac_config.smi_gpio.mdc_num = this->mdc_pin_;
  emac_config.smi_gpio.mdio_num = this->mdio_pin_;
  emac_config.clock_config.rmii.clock_mode = this->clk_out_ ? EMAC_CLK_OUT : EMAC_CLK_EXT_IN;
  emac_config.clock_config.rmii.clock_gpio = static_cast<emac_rmii_clock_gpio_t>(this->clk_gpio_);

  esp_eth_mac_t *mac = esp_eth_mac_new_esp32(&emac_config, &mac_config);
  if (mac == nullptr) {
    ESP_LOGE(TAG, "esp_eth_mac_new_esp32 failed");
    this->record_failure_("esp_eth_mac_new_esp32 -> NULL", 0);
    return false;
  }
  esp_eth_phy_t *phy = esp_eth_phy_new_lan87xx(&phy_config);
  if (phy == nullptr) {
    ESP_LOGE(TAG, "esp_eth_phy_new_lan87xx failed");
    this->record_failure_("esp_eth_phy_new_lan87xx -> NULL", 0);
    mac->del(mac);
    return false;
  }

  // stack_input 留空：收到的帧由 esp_eth 直接丢弃，我们不挂 netif
  esp_eth_config_t eth_config = ETH_DEFAULT_CONFIG(mac, phy);
  esp_eth_handle_t handle = nullptr;
  esp_err_t err = esp_eth_driver_install(&eth_config, &handle);
  if (err != ESP_OK) {
    ESP_LOGE(TAG, "esp_eth_driver_install failed: %s", esp_err_to_name(err));
    this->record_failure_("esp_eth_driver_install", (int) err);
    phy->del(phy);
    mac->del(mac);
    return false;
  }

  // 用芯片以太网 MAC（与 WiFi MAC 相差固定偏移），保证源地址合法
  esp_read_mac(this->src_mac_, ESP_MAC_ETH);
  esp_eth_ioctl(handle, ETH_CMD_S_MAC_ADDR, this->src_mac_);

  esp_event_handler_register(ETH_EVENT, ESP_EVENT_ANY_ID, &EthWol::eth_event_handler_, this);

  err = esp_eth_start(handle);
  if (err != ESP_OK) {
    ESP_LOGE(TAG, "esp_eth_start failed: %s", esp_err_to_name(err));
    this->record_failure_("esp_eth_start", (int) err);
    ESP_LOGE(TAG, "  -> 若是 PHY 探测/复位失败，检查 phy_addr（WT32-ETH01 通常为 1，");
    ESP_LOGE(TAG, "     也可设 phy_addr: auto 让驱动扫描）与 GPIO0 上的 50MHz 时钟");
    esp_eth_driver_uninstall(handle);
    phy->del(phy);
    mac->del(mac);
    return false;
  }

  this->handle_ = handle;
  this->phy_ = phy;
  return true;
#else
  ESP_LOGE(TAG, "eth_wol is only supported on ESP32");
  return false;
#endif
}

void EthWol::eth_event_handler_(void *arg, const char *event_base, int32_t event_id, void *event_data) {
  (void) arg;
  (void) event_base;
  (void) event_data;
  switch (event_id) {
    case ETHERNET_EVENT_CONNECTED:
      ESP_LOGI(TAG, "Ethernet link up");
      break;
    case ETHERNET_EVENT_DISCONNECTED:
      ESP_LOGW(TAG, "Ethernet link down (网线未插?)");
      break;
    case ETHERNET_EVENT_START:
      ESP_LOGD(TAG, "Ethernet driver started");
      break;
    case ETHERNET_EVENT_STOP:
      ESP_LOGD(TAG, "Ethernet driver stopped");
      break;
    default:
      break;
  }
}

size_t EthWol::build_frame_(uint8_t *buffer, const uint8_t *target_mac, uint16_t port, WolFrameMode mode) const {
  size_t pos = 0;

  // 以太网头：目的地址广播
  for (int i = 0; i < 6; i++)
    buffer[pos++] = 0xFF;
  for (int i = 0; i < 6; i++)
    buffer[pos++] = this->src_mac_[i];

  if (mode == WOL_FRAME_RAW) {
    buffer[pos++] = 0x08;  // EtherType: Wake-on-LAN
    buffer[pos++] = 0x42;
  } else {
    buffer[pos++] = 0x08;  // EtherType: IPv4
    buffer[pos++] = 0x00;

    uint8_t *ip = buffer + pos;
    const uint16_t ip_total_len = 20 + 8 + WOL_PAYLOAD_LEN;
    ip[0] = 0x45;  // IPv4, IHL=5
    ip[1] = 0x00;  // DSCP/ECN
    ip[2] = ip_total_len >> 8;
    ip[3] = ip_total_len & 0xFF;
    ip[4] = 0x00;  // identification
    ip[5] = 0x00;
    ip[6] = 0x40;  // flags: don't fragment
    ip[7] = 0x00;
    ip[8] = 64;    // TTL
    ip[9] = 17;    // UDP
    ip[10] = 0x00;  // checksum 稍后填
    ip[11] = 0x00;
    // 源 0.0.0.0：本机没有 IP，也不想为了发包去要一个
    for (int i = 12; i < 16; i++)
      ip[i] = 0x00;
    // 目的 255.255.255.255
    for (int i = 16; i < 20; i++)
      ip[i] = 0xFF;

    uint32_t sum = 0;
    for (int i = 0; i < 20; i += 2)
      sum += (static_cast<uint32_t>(ip[i]) << 8) | ip[i + 1];
    while (sum >> 16)
      sum = (sum & 0xFFFF) + (sum >> 16);
    const uint16_t checksum = static_cast<uint16_t>(~sum);
    ip[10] = checksum >> 8;
    ip[11] = checksum & 0xFF;
    pos += 20;

    // UDP 头：源端口 9（惯例），目的端口可配；校验和 0 表示不校验
    const uint16_t udp_len = 8 + WOL_PAYLOAD_LEN;
    buffer[pos++] = 0x00;
    buffer[pos++] = 0x09;
    buffer[pos++] = static_cast<uint8_t>(port >> 8);
    buffer[pos++] = static_cast<uint8_t>(port & 0xFF);
    buffer[pos++] = static_cast<uint8_t>(udp_len >> 8);
    buffer[pos++] = static_cast<uint8_t>(udp_len & 0xFF);
    buffer[pos++] = 0x00;
    buffer[pos++] = 0x00;
  }

  // 载荷：6 字节 0xFF + 目标 MAC ×16
  for (int i = 0; i < 6; i++)
    buffer[pos++] = 0xFF;
  for (int repeat = 0; repeat < 16; repeat++) {
    for (int i = 0; i < 6; i++)
      buffer[pos++] = target_mac[i];
  }
  return pos;
}

bool EthWol::send_magic_packet(const uint8_t *target_mac, uint16_t port, WolFrameMode mode, uint8_t repeat) {
  if (target_mac == nullptr)
    return false;

  if (this->handle_ == nullptr) {
    ESP_LOGE(TAG, "Ethernet driver 未就绪，无法发送 WOL");
    return false;
  }

  ESP_LOGI(TAG, "Sending WOL magic packet to %02X:%02X:%02X:%02X:%02X:%02X (port %u, %s, x%u)",
           target_mac[0], target_mac[1], target_mac[2], target_mac[3], target_mac[4], target_mac[5],
           static_cast<unsigned>(port), mode == WOL_FRAME_RAW ? "raw" : "udp",
           static_cast<unsigned>(repeat));

  // 链路断开时也照发：PHY 自报 down 但链路实际可用的情况偶尔存在，发出去代价很小
#if defined(USE_ESP32)
  auto *phy = static_cast<esp_eth_phy_t *>(this->phy_);
  if (phy != nullptr && phy->get_link(phy) != ESP_OK)
    ESP_LOGW(TAG, "Ethernet link is down, packet may be lost");
#endif

  uint8_t frame[FRAME_BUFFER_LEN];
  const size_t len = this->build_frame_(frame, target_mac, port, mode);

  if (repeat == 0)
    repeat = 1;

  esp_err_t err = ESP_OK;
  for (uint8_t i = 0; i < repeat; i++) {
    err = esp_eth_transmit(reinterpret_cast<esp_eth_handle_t>(this->handle_), frame, len);
    if (err != ESP_OK) {
      ESP_LOGW(TAG, "esp_eth_transmit failed: %s", esp_err_to_name(err));
      break;
    }
  }
  if (err == ESP_OK)
    ESP_LOGD(TAG, "WOL packet sent (%u bytes)", static_cast<unsigned>(len));
  return err == ESP_OK;
}

void EthWol::dump_config() {
  ESP_LOGCONFIG(TAG, "eth_wol (raw LAN8720, no lwIP):");
  ESP_LOGCONFIG(TAG, "  MDC pin: GPIO%d", this->mdc_pin_);
  ESP_LOGCONFIG(TAG, "  MDIO pin: GPIO%d", this->mdio_pin_);
  ESP_LOGCONFIG(TAG, "  RMII clock: %s (GPIO%d)", this->clk_out_ ? "internal output" : "external input",
                this->clk_gpio_);
  if (this->phy_addr_ < 0)
    ESP_LOGCONFIG(TAG, "  PHY address: auto (MDIO scan)");
  else
    ESP_LOGCONFIG(TAG, "  PHY address: %d", this->phy_addr_);
  if (this->power_pin_ >= 0)
    ESP_LOGCONFIG(TAG, "  PHY reset/power pin: GPIO%d", this->power_pin_);
  ESP_LOGCONFIG(TAG, "  Source MAC: %02X:%02X:%02X:%02X:%02X:%02X", this->src_mac_[0], this->src_mac_[1],
                this->src_mac_[2], this->src_mac_[3], this->src_mac_[4], this->src_mac_[5]);
  ESP_LOGCONFIG(TAG, "  Driver: %s", this->handle_ != nullptr ? "running" : "not initialized");
  if (this->init_failure_[0] != '\0')
    ESP_LOGCONFIG(TAG, "  Init failure: %s", this->init_failure_);
}

}  // namespace eth_wol
