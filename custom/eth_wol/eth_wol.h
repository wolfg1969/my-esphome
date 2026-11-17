#pragma once

#include "esphome/core/component.h"

#include <cstddef>
#include <cstdint>

namespace eth_wol {

/// 魔术包的二层封装方式
enum WolFrameMode : uint8_t {
  /// 以太网 + IPv4 + UDP（目的端口可配），兼容性最好
  WOL_FRAME_UDP = 0,
  /// 纯二层帧，EtherType 0x0842，无端口概念
  WOL_FRAME_RAW = 1,
};

/// 直接驱动 ESP32 EMAC + LAN8720，只发原始以太网帧，不接 lwIP。
class EthWol : public esphome::Component {
 public:
  EthWol();

  void setup() override;
  void dump_config() override;
  float get_setup_priority() const override;

  void set_mdc_pin(int pin) { this->mdc_pin_ = pin; }
  void set_mdio_pin(int pin) { this->mdio_pin_ = pin; }
  void set_clock(bool clock_out, int clock_gpio) {
    this->clk_out_ = clock_out;
    this->clk_gpio_ = clock_gpio;
  }
  void set_phy_addr(int phy_addr) { this->phy_addr_ = phy_addr; }
  void set_power_pin(int pin) { this->power_pin_ = pin; }

  /// 发送 WOL 魔术包。target_mac 为 6 字节目标网卡地址。
  bool send_magic_packet(const uint8_t *target_mac, uint16_t port, WolFrameMode mode, uint8_t repeat);

  bool is_ready() const { return this->handle_ != nullptr; }

  /// button 平台通过它拿到实例（YAML 里不用写 eth_wol_id）
  static EthWol *global_instance;

 protected:
  bool init_driver_();
  void record_failure_(const char *step, int err);
  size_t build_frame_(uint8_t *buffer, const uint8_t *target_mac, uint16_t port, WolFrameMode mode) const;
  static void eth_event_handler_(void *arg, const char *event_base, int32_t event_id, void *event_data);

  int mdc_pin_{-1};
  int mdio_pin_{-1};
  bool clk_out_{false};
  int clk_gpio_{0};
  int phy_addr_{0};
  int power_pin_{-1};

  void *handle_{nullptr};  // esp_eth_handle_t
  void *phy_{nullptr};     // esp_eth_phy_t*
  uint8_t src_mac_[6]{0, 0, 0, 0, 0, 0};
  /// 初始化失败时记下是哪一步 + errno，dump_config 里会打出来，方便贴日志定位
  char init_failure_[80]{0};
};

}  // namespace eth_wol
