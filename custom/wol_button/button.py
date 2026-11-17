"""Wake-on-LAN button，发包走 custom/eth_wol 拉起的原始以太网口。

用法::

    button:
      - platform: wol_button
        name: "turn on gaming pc"
        target_mac_address: "9C:6B:00:9D:35:19"
        port: 9
"""

import esphome.codegen as cg
import esphome.config_validation as cv
from esphome.components import button
from esphome.const import CONF_ID

DEPENDENCIES = ["eth_wol"]

CONF_TARGET_MAC_ADDRESS = "target_mac_address"
CONF_PORT = "port"
CONF_MODE = "mode"
CONF_SEND_REPEAT = "send_repeat"

wol_button_ns = cg.esphome_ns.namespace("eth_wol")

WolButton = wol_button_ns.class_("WolButton", button.Button, cg.Component)

WolFrameMode = wol_button_ns.enum("WolFrameMode")
WOL_MODES = {
    "udp": WolFrameMode.WOL_FRAME_UDP,
    "raw": WolFrameMode.WOL_FRAME_RAW,
}

CONFIG_SCHEMA = (
    button.button_schema(WolButton)
    .extend(cv.COMPONENT_SCHEMA)
    .extend(
        {
            cv.Required(CONF_TARGET_MAC_ADDRESS): cv.mac_address,
            cv.Optional(CONF_PORT, default=9): cv.int_range(min=1, max=65535),
            cv.Optional(CONF_MODE, default="udp"): cv.one_of(*WOL_MODES, lower=True),
            cv.Optional(CONF_SEND_REPEAT, default=3): cv.int_range(min=1, max=16),
        }
    )
)


async def to_code(config):
    var = cg.new_Pvariable(config[CONF_ID])
    cg.add(var.set_target_mac(*config[CONF_TARGET_MAC_ADDRESS].parts))
    cg.add(var.set_port(config[CONF_PORT]))
    cg.add(var.set_mode(WOL_MODES[config[CONF_MODE]]))
    cg.add(var.set_send_repeat(config[CONF_SEND_REPEAT]))
    await cg.register_component(var, config)
    await button.register_button(var, config)
