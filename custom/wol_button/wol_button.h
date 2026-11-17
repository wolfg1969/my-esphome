#pragma once

#include "esphome/core/component.h"
#include "esphome/components/button/button.h"

#include "../eth_wol/eth_wol.h"

namespace eth_wol {

class WolButton : public esphome::button::Button, public esphome::Component {
 public:
  void set_target_mac(uint8_t a, uint8_t b, uint8_t c, uint8_t d, uint8_t e, uint8_t f) {
    this->target_mac_[0] = a;
    this->target_mac_[1] = b;
    this->target_mac_[2] = c;
    this->target_mac_[3] = d;
    this->target_mac_[4] = e;
    this->target_mac_[5] = f;
  }
  void set_port(uint16_t port) { this->port_ = port; }
  void set_mode(WolFrameMode mode) { this->mode_ = mode; }
  void set_send_repeat(uint8_t repeat) { this->repeat_ = repeat; }

 protected:
  void press_action() override;

  uint8_t target_mac_[6]{0, 0, 0, 0, 0, 0};
  uint16_t port_{9};
  WolFrameMode mode_{WOL_FRAME_UDP};
  uint8_t repeat_{3};
};

}  // namespace eth_wol
