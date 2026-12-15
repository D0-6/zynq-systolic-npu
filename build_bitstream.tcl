# build_bitstream.tcl - Vivado build for EDI-NPU (100 MHz + AXI DMA)
# Run: D:\Vivado\2025.2\Vivado\bin\vivado.bat -mode batch -source D:\Projects\EDI-NPU\build_bitstream.tcl

set proj_xpr "D:/Projects/Vivado_Projects/EDI_NPU_SEM5/EDI_NPU_SEM5.xpr"
set rtl_dir  "D:/Projects/EDI-NPU/verilog"
set xdc_file "D:/Projects/EDI-NPU/constraints/pynq_z2.xdc"
set out_dir  "D:/Projects/EDI-NPU/pynqz2"

proc safe_connect_net {pin_a pin_b} {
    set pa [get_bd_pins -quiet $pin_a]
    set pb [get_bd_pins -quiet $pin_b]
    if {[llength $pa] == 0 || [llength $pb] == 0} {
        error "Missing BD pin(s): $pin_a -> $pin_b"
    }
    set na [get_bd_nets -quiet -of_objects $pa]
    set nb [get_bd_nets -quiet -of_objects $pb]
    if {[llength $nb] > 0 && $na != $nb} {
        disconnect_bd_net $nb $pb
    }
    if {$na == "" || $na != [get_bd_nets -quiet -of_objects $pb]} {
        connect_bd_net $pa $pb
    }
}

proc safe_connect_intf {intf_a intf_b} {
    set ia [get_bd_intf_pins -quiet $intf_a]
    set ib [get_bd_intf_pins -quiet $intf_b]
    if {[llength $ia] == 0 || [llength $ib] == 0} {
        error "Missing BD intf pin(s): $intf_a -> $intf_b"
    }
    set na [get_bd_intf_nets -quiet -of_objects $ia]
    set nb [get_bd_intf_nets -quiet -of_objects $ib]
    if {[llength $nb] > 0 && $na != $nb} {
        delete_bd_objs $nb
    }
    if {[llength [get_bd_intf_nets -quiet -of_objects $ia]] == 0} {
        connect_bd_intf_net $ia $ib
    }
}

puts "Opening project: $proj_xpr"
open_project $proj_xpr

# Prune any missing/stale file references (cleanup)
foreach fs {sources_1 sim_1 constrs_1} {
    foreach f [get_files -quiet -of_objects [get_filesets $fs]] {
        if {![file exists $f] && ![string match "*.bd" $f]} {
            puts "  Removing stale/missing reference from ${fs}: $f"
            remove_files -fileset $fs $f
        }
    }
}

# Ensure constraint file is added to constrs_1
if {[file exists $xdc_file] && [llength [get_files -quiet -of_objects [get_filesets constrs_1] "*pynq_z2.xdc"]] == 0} {
    puts "  Adding XDC constraint file: $xdc_file"
    add_files -fileset constrs_1 $xdc_file
}

# Ensure all RTL files and memory initialization files are in sources_1
set rtl_files {
    npu_top.v
    npu_controller.v
    addr_gen.v
    axi4_lite_slave.v
    systolic_8x8_array.v
    systolic_core.v
    pe_int8.v
    act_buffer.v
    act_sram.v
    weight_rom.v
    weight_rom_64.v
    bias_add.v
    relu_unit.v
    requantize.v
    maxpool_2x2.v
    argmax_10.v
}

foreach f $rtl_files {
    set full_f "$rtl_dir/$f"
    if {[llength [get_files -quiet -of_objects [get_filesets sources_1] "*/$f"]] == 0} {
        puts "  Adding RTL file: $full_f"
        add_files -fileset sources_1 $full_f
    }
}

foreach memf {weights.mem weights_64.mem} {
    set full_m "$rtl_dir/$memf"
    if {[llength [get_files -quiet -of_objects [get_filesets sources_1] "*/$memf"]] == 0} {
        puts "  Adding MEM file: $full_m"
        add_files -fileset sources_1 $full_m
    }
}

update_compile_order -fileset sources_1

puts "Updating block design for 100 MHz + AXI DMA"
open_bd_design [get_files "*EDI_NPU_SEM5.bd"]

# 2a. Configure PS7 for 100 MHz FCLK_CLK0 and enable S_AXI_HP0 (64-bit DDR DMA port)
set_property -dict [list \
    CONFIG.PCW_FPGA0_PERIPHERAL_FREQMHZ {100} \
    CONFIG.PCW_USE_S_AXI_HP0 {1} \
] [get_bd_cells processing_system7_0]

# 2b. Update npu_top module reference to expose S_AXIS and M_AXIS ports
update_module_reference EDI_NPU_SEM5_npu_top_0_0

# 2c. Expand smartconnect_0 to 2 masters (M00: npu_top_0 S_AXI, M01: axi_dma_0 S_AXI_LITE)
set_property -dict [list CONFIG.NUM_SI {1} CONFIG.NUM_MI {2}] [get_bd_cells smartconnect_0]

# 2d. Add or configure AXI DMA (Simple Direct Register mode, DRE enabled)
if {[llength [get_bd_cells -quiet axi_dma_0]] == 0} {
    create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 axi_dma_0
}
set_property -dict [list \
    CONFIG.c_include_sg {0} \
    CONFIG.c_sg_include_stscntrl_strm {0} \
    CONFIG.c_include_mm2s {1} \
    CONFIG.c_include_s2mm {1} \
    CONFIG.c_m_axi_mm2s_data_width {64} \
    CONFIG.c_m_axi_s2mm_data_width {64} \
    CONFIG.c_m_axis_mm2s_tdata_width {32} \
    CONFIG.c_s_axis_s2mm_tdata_width {32} \
    CONFIG.c_include_mm2s_dre {1} \
    CONFIG.c_include_s2mm_dre {1} \
    CONFIG.c_mm2s_burst_size {16} \
    CONFIG.c_s2mm_burst_size {16} \
] [get_bd_cells axi_dma_0]

# 2e. Add or configure smartconnect_1 (2 DMA Masters -> PS7 S_AXI_HP0)
if {[llength [get_bd_cells -quiet smartconnect_1]] == 0} {
    create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 smartconnect_1
}
set_property -dict [list CONFIG.NUM_SI {2} CONFIG.NUM_MI {1}] [get_bd_cells smartconnect_1]

# 2f. Wire clocks (100 MHz FCLK_CLK0) & synchronous resets
safe_connect_net processing_system7_0/FCLK_CLK0 processing_system7_0/S_AXI_HP0_ACLK
safe_connect_net processing_system7_0/FCLK_CLK0 axi_dma_0/s_axi_lite_aclk
safe_connect_net processing_system7_0/FCLK_CLK0 axi_dma_0/m_axi_mm2s_aclk
safe_connect_net processing_system7_0/FCLK_CLK0 axi_dma_0/m_axi_s2mm_aclk
safe_connect_net processing_system7_0/FCLK_CLK0 smartconnect_1/aclk

safe_connect_net proc_sys_reset_0/peripheral_aresetn axi_dma_0/axi_resetn
safe_connect_net proc_sys_reset_0/peripheral_aresetn smartconnect_1/aresetn

# 2g. Wire AXI4-Lite control, AXI4 HP0 memory, and AXI4-Stream MM2S/S2MM buses
proc find_intf_ci {cell pattern mode} {
    foreach p [get_bd_intf_pins -quiet "${cell}/*"] {
        if {[string match -nocase "*${pattern}*" [file tail $p]] && [get_property MODE $p] eq $mode} {
            return $p
        }
    }
    error "Could not find $mode interface matching '$pattern' on cell '$cell' (available: [get_bd_intf_pins -quiet ${cell}/*])"
}

set npu_s_axis [find_intf_ci npu_top_0 "axis" "Slave"]
set npu_m_axis [find_intf_ci npu_top_0 "axis" "Master"]

safe_connect_intf smartconnect_0/M01_AXI    axi_dma_0/S_AXI_LITE
safe_connect_intf axi_dma_0/M_AXI_MM2S    smartconnect_1/S00_AXI
safe_connect_intf axi_dma_0/M_AXI_S2MM    smartconnect_1/S01_AXI
safe_connect_intf smartconnect_1/M00_AXI    processing_system7_0/S_AXI_HP0
safe_connect_intf axi_dma_0/M_AXIS_MM2S   $npu_s_axis
safe_connect_intf $npu_m_axis             axi_dma_0/S_AXIS_S2MM

# 2h. Assign BD addresses & validate cleanly
assign_bd_address
validate_bd_design
save_bd_design
generate_target all [get_files "*EDI_NPU_SEM5.bd"]

puts "Regenerating wrapper and compile order"
set bd_file [get_files "*EDI_NPU_SEM5.bd"]
make_wrapper -files $bd_file -top -force
update_compile_order -fileset sources_1

puts "Running synth_1"
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    error "Synthesis failed! Status: [get_property STATUS [get_runs synth_1]]"
}

puts "Running impl_1 -> write_bitstream"
reset_run impl_1
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    error "Implementation/Bitstream failed! Status: [get_property STATUS [get_runs impl_1]]"
}

puts "Checking post-route timing and utilization"
open_run impl_1
report_timing_summary -file "$out_dir/impl_timing_summary.rpt"
report_utilization    -file "$out_dir/impl_utilization.rpt"

set wns [get_property STATS.WNS [get_runs impl_1]]
set tns [get_property STATS.TNS [get_runs impl_1]]
set whs [get_property STATS.WHS [get_runs impl_1]]
puts "TIMING_CHECK_100MHZ: WNS=${wns} ns | TNS=${tns} ns | WHS=${whs} ns"
if {$wns < 0.0 || $tns < 0.0} {
    error "TIMING FAILED AT 100 MHz: WNS=$wns, TNS=$tns"
}

puts "Exporting npu.bit and npu.hwh to $out_dir"
set bit_src "D:/Projects/Vivado_Projects/EDI_NPU_SEM5/EDI_NPU_SEM5.runs/impl_1/EDI_NPU_SEM5_wrapper.bit"
set hwh_src "D:/Projects/Vivado_Projects/EDI_NPU_SEM5/EDI_NPU_SEM5.gen/sources_1/bd/EDI_NPU_SEM5/hw_handoff/EDI_NPU_SEM5.hwh"

file mkdir $out_dir
file copy -force $bit_src "$out_dir/npu.bit"
file copy -force $hwh_src "$out_dir/npu.hwh"

puts "Build complete: $out_dir/npu.bit, $out_dir/npu.hwh"
puts "Exported Bitstream : $out_dir/npu.bit"
puts "Exported HWH       : $out_dir/npu.hwh"
close_project
