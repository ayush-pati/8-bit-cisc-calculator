#!/bin/bash
#=============================================================================
# run_extra.sh  -  the two additional checks of Section 7.8 of the report
#
#   1. 400 random programs on the Verilog processor and on the Python
#      reference model; everything must agree          (about 1 minute)
#   2. every calculation of the calculator program, 256 x 256 x 3, on the
#      reference model                                 (about 1 minute)
#
# Needs:  Icarus Verilog (iverilog, vvp) and Python 3
# Use:    ./extra_verification/run_extra.sh
#=============================================================================
cd "$(dirname "$0")/.." || exit 1
python3 extra_verification/run_cosim.py 1 401   | tee extra_verification/cosim_400_programs.log
python3 extra_verification/exhaustive_fw.py     | tee extra_verification/all_calculations.log
