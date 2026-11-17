"""eth_wol - 直接驱动板载 LAN8720（WT32-ETH01），不做联网。

ESPHome 自带的 ``ethernet:`` 组件与 ``wifi:`` 互斥（``CONFLICTS_WITH = ["wifi"]``），
而且会挂到 lwIP 上要求配 IP。本组件绕开这一层：只用 ESP-IDF 的 ``esp_eth``
把 EMAC + LAN8720 拉起来，收发原始二层帧，不创建 netif、不配 IP、不启动 DHCP。
这样 WiFi 继续负责接入 HA，网口只负责往链路对端发 Wake-on-LAN 魔术包。

配合 ``custom/wol_button``（button 平台）使用。
"""

import esphome.codegen as cg
import esphome.config_validation as cv
from esphome import pins
from esphome.const import CONF_ID
from esphome.core import CORE

DEPENDENCIES = ["esp32"]
# network 组件负责创建 IDF 默认事件循环，esp_eth 的链路状态事件依赖它
AUTO_LOAD = ["network"]

CONF_MDC_PIN = "mdc_pin"
CONF_MDIO_PIN = "mdio_pin"
CONF_CLK_MODE = "clk_mode"
CONF_PHY_ADDR = "phy_addr"
CONF_POWER_PIN = "power_pin"

eth_wol_ns = cg.esphome_ns.namespace("eth_wol")
EthWol = eth_wol_ns.class_("EthWol", cg.Component)

# clk_mode -> (clock_out, clock_gpio)
#   GPIO0_IN  : 外部 50MHz 时钟从 GPIO0 输入（WT32-ETH01 常见接法，且是 WiFi 共存唯一稳妥选择）
#   GPIO0_OUT : 由内部 APLL 输出到 GPIO0（部分批次可用，但与 WiFi 抢时钟，不推荐）
#   GPIO16_OUT / GPIO17_OUT : 内部时钟输出到 16 / 17
CLK_MODES = {
    "GPIO0_IN": (False, 0),
    "CLK_EXT_IN": (False, 0),
    "GPIO0_OUT": (True, 0),
    "GPIO16_OUT": (True, 16),
    "GPIO17_OUT": (True, 17),
}

CONFIG_SCHEMA = cv.All(
    cv.Schema(
        {
            cv.GenerateID(): cv.declare_id(EthWol),
            cv.Required(CONF_MDC_PIN): pins.internal_gpio_output_pin_number,
            cv.Required(CONF_MDIO_PIN): pins.internal_gpio_output_pin_number,
            cv.Optional(CONF_CLK_MODE, default="GPIO0_IN"): cv.one_of(
                *CLK_MODES, lower=False
            ),
            # -1 或 "auto" = 让 IDF 扫 MDIO 0..31 自动探测 PHY 地址
            cv.Optional(CONF_PHY_ADDR, default=0): cv.Any(
                cv.int_range(min=-1, max=31), cv.one_of("auto", lower=True)
            ),
            cv.Optional(CONF_POWER_PIN): pins.internal_gpio_output_pin_number,
        }
    ),
    cv.only_on_esp32,
    cv.only_with_framework("esp-idf"),
)


async def to_code(config):
    from esphome.components.esp32 import (
        add_idf_sdkconfig_option,
        include_builtin_idf_component,
    )

    var = cg.new_Pvariable(config[CONF_ID])
    await cg.register_component(var, config)

    # esp_eth 在 ESPHome 里默认被排除（只有 ethernet 组件才会加回来）
    include_builtin_idf_component("esp_eth")
    add_idf_sdkconfig_option("CONFIG_ETH_USE_ESP32_EMAC", True)

    clk_out, clk_gpio = CLK_MODES[config[CONF_CLK_MODE]]
    # ETH_ESP32_EMAC_DEFAULT_CONFIG() 里的 #if 链要求 RMII 时钟方向是被选中的 choice
    add_idf_sdkconfig_option("CONFIG_ETH_RMII_CLK_INPUT", not clk_out)
    add_idf_sdkconfig_option("CONFIG_ETH_RMII_CLK_OUTPUT", clk_out)
    if clk_out:
        if clk_gpio == 0:
            add_idf_sdkconfig_option("CONFIG_ETH_RMII_CLK_OUTPUT_GPIO0", True)
        else:
            add_idf_sdkconfig_option("CONFIG_ETH_RMII_CLK_OUTPUT_GPIO0", False)
            add_idf_sdkconfig_option("CONFIG_ETH_RMII_CLK_OUT_GPIO", clk_gpio)

    cg.add(var.set_mdc_pin(config[CONF_MDC_PIN]))
    cg.add(var.set_mdio_pin(config[CONF_MDIO_PIN]))
    cg.add(var.set_clock(clk_out, clk_gpio))
    phy_addr = config[CONF_PHY_ADDR]
    if isinstance(phy_addr, str):  # "auto"
        phy_addr = -1
    cg.add(var.set_phy_addr(phy_addr))
    if CONF_POWER_PIN in config:
        cg.add(var.set_power_pin(config[CONF_POWER_PIN]))

    cg.add_define("USE_ETH_WOL")
