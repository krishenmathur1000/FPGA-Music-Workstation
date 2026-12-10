# HDMI output pins for the Urbana board, copied from ECE385 Lab 7 lab7_top.xdc.
# Use together with urbana_audio.xdc (clk, reset, switches, audio) when the
# top module has HDMI ports (e.g. urbana_hdmi_bringup_top).
set_property -dict {PACKAGE_PIN V17 IOSTANDARD TMDS_33} [get_ports hdmi_tmds_clk_n]
set_property -dict {PACKAGE_PIN U16 IOSTANDARD TMDS_33} [get_ports hdmi_tmds_clk_p]
set_property -dict {PACKAGE_PIN U18 IOSTANDARD TMDS_33} [get_ports {hdmi_tmds_data_n[0]}]
set_property -dict {PACKAGE_PIN R17 IOSTANDARD TMDS_33} [get_ports {hdmi_tmds_data_n[1]}]
set_property -dict {PACKAGE_PIN T14 IOSTANDARD TMDS_33} [get_ports {hdmi_tmds_data_n[2]}]
set_property -dict {PACKAGE_PIN U17 IOSTANDARD TMDS_33} [get_ports {hdmi_tmds_data_p[0]}]
set_property -dict {PACKAGE_PIN R16 IOSTANDARD TMDS_33} [get_ports {hdmi_tmds_data_p[1]}]
set_property -dict {PACKAGE_PIN R14 IOSTANDARD TMDS_33} [get_ports {hdmi_tmds_data_p[2]}]

# Pixel-clock reset synchronizer (hdmi_display_top: pix_rst_sync). Its preset
# comes from the 100 MHz reset and the MMCM 'locked', asynchronously by
# design: the two flops re-time the release to clk_pix. Don't time the
# preset pin as a 100 MHz -> 25 MHz path (it showed as a -2.0 ns recovery
# violation in the first workstation build).
set_false_path -to [get_pins -hierarchical -filter {NAME =~ *pix_rst_sync_reg*/PRE}]
