#include "wol_button.h"

#include "esphome/core/log.h"

namespace eth_wol {

static const char *const TAG = "wol_button";

void WolButton::press_action() {
  EthWol *eth = EthWol::global_instance;
  if (eth == nullptr) {
    ESP_LOGE(TAG, "eth_wol 未配置，无法发送 WOL（YAML 需要 eth_wol: 块）");
    return;
  }
  eth->send_magic_packet(this->target_mac_, this->port_, this->mode_, this->repeat_);
}

}  // namespace eth_wol
