// Timing constraints - Tang Primer 20K image lab
create_clock -name I_clk    -period 37.037 -waveform {0 18.518} [get_ports {I_clk}] -add
create_clock -name clk_lcd  -period 111.11 -waveform {0 55.555} [get_nets {clk_lcd}] -add
create_clock -name clk_cam  -period 83.333 -waveform {0 41.666} [get_nets {clk_cam}] -add
create_clock -name CAM_PCLK -period 25.000 -waveform {0 12.500} [get_ports {CAM_PCLK}] -add

// Domains only talk through synchronisers and the dual-clock frame buffer
set_clock_groups -asynchronous -group [get_clocks {I_clk}] -group [get_clocks {CAM_PCLK}] -group [get_clocks {clk_lcd}] -group [get_clocks {clk_cam}]
