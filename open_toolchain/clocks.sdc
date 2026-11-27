# Clock targets for nextpnr (its SDC reader only takes create_clock; clocks
# without a path between them are treated as unrelated anyway).
create_clock -name I_clk    -period 37.037 [get_ports {I_clk}]
create_clock -name CAM_PCLK -period 25.000 [get_ports {CAM_PCLK}]
