# run_integration.ps1
# Run all individual testbenches + integration test
# Run from: D:\Projects\EDI-NPU\
# Requires: iverilog + vvp in PATH

$pass = 0
$fail = 0
$vdir = "verilog"
$tdir = "testbench"

Write-Host ""
Write-Host "======================================" -ForegroundColor Cyan
Write-Host "  EDI-NPU FULL TEST SUITE" -ForegroundColor Cyan
Write-Host "======================================" -ForegroundColor Cyan

# ── Individual module tests ─────────────────────────────────
$tests = @(
    @{ name="pe_int8";
       src="$vdir/pe_int8.v";
       tb="$tdir/tb_pe_int8.v" },

    @{ name="bias_add";
       src="$vdir/bias_add.v";
       tb="$tdir/tb_bias_add.v" },

    @{ name="relu";
       src="$vdir/relu_unit.v";
       tb="$tdir/tb_relu.v" },

    @{ name="requantize";
       src="$vdir/requantize.v";
       tb="$tdir/tb_requantize.v" },

    @{ name="maxpool_2x2";
       src="$vdir/maxpool_2x2.v";
       tb="$tdir/tb_maxpool2x2.v" },

    @{ name="argmax_10";
       src="$vdir/argmax_10.v";
       tb="$tdir/tb_argmax_10.v" },

    @{ name="act_buffer";
       src="$vdir/act_buffer.v";
       tb="$tdir/tb_act_buffer.v" },

    @{ name="weight_rom";
       src="$vdir/weight_rom.v";
       tb="$tdir/tb_weight_rom.v" },

    @{ name="sys_8x8_array";
       src="$vdir/pe_int8.v $vdir/systolic_8x8_array.v";
       tb="$tdir/tb_sys_8x8_array.v" }
)

foreach ($t in $tests) {
    Write-Host "`n--- $($t.name) ---" -ForegroundColor Yellow
    $cmd = "iverilog -g2012 -o sim.vvp $($t.src) $($t.tb)"
    Invoke-Expression $cmd 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-Host "COMPILE ERROR" -ForegroundColor Red
        $fail++; continue
    }
    $out = vvp sim.vvp
    Write-Host ($out -join "`n")
    $f = ($out | Select-String "FAIL").Count
    $p = ($out | Select-String "PASS").Count
    if ($f -eq 0) {
        Write-Host "RESULT: $p PASS" -ForegroundColor Green; $pass++
    } else {
        Write-Host "RESULT: $f FAIL" -ForegroundColor Red; $fail++
    }
}

# ── Integration test ────────────────────────────────────────
Write-Host "`n======================================" -ForegroundColor Cyan
Write-Host "  INTEGRATION TEST" -ForegroundColor Cyan
Write-Host "======================================" -ForegroundColor Cyan

$int_src = "$vdir/pe_int8.v $vdir/systolic_8x8_array.v $vdir/addr_gen.v " +
           "$vdir/weight_rom.v $vdir/act_buffer.v $vdir/bias_add.v " +
           "$vdir/relu_unit.v $vdir/requantize.v $vdir/maxpool_2x2.v " +
           "$vdir/argmax_10.v $vdir/npu_controller.v $vdir/axi4_lite_slave.v"

$int_tb = "testbench/tb_integration.v"

$cmd = "iverilog -g2012 -o sim_int.vvp $int_src $int_tb"
Invoke-Expression $cmd 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Host "INTEGRATION COMPILE ERROR" -ForegroundColor Red
    $fail++
} else {
    $out = vvp sim_int.vvp
    Write-Host ($out -join "`n")
    $f = ($out | Select-String "FAIL").Count
    $p = ($out | Select-String "PASS").Count
    if ($f -eq 0) {
        Write-Host "INTEGRATION: ALL $p PASS" -ForegroundColor Green
        $pass++
    } else {
        Write-Host "INTEGRATION: $f FAIL" -ForegroundColor Red
        $fail++
    }
}

# ── Summary ─────────────────────────────────────────────────
Write-Host ""
Write-Host "======================================" -ForegroundColor Cyan
Write-Host "  SUMMARY: $pass passed, $fail failed"
if ($fail -eq 0) {
    Write-Host "  ALL TESTS PASSED — READY FOR VIVADO" -ForegroundColor Green
} else {
    Write-Host "  FIX FAILURES BEFORE VIVADO" -ForegroundColor Red
}
Write-Host "======================================" -ForegroundColor Cyan

# cleanup
Remove-Item -ErrorAction SilentlyContinue sim.vvp, sim_int.vvp