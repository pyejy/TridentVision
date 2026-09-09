import subprocess, os
os.chdir(r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi")
out = open("qspi_progflash_rearch.log", "w")
p = subprocess.Popen(
    ["cmd", "/c", "set PROCESSOR_ARCHITECTURE=AMD64&& D:\\Xilinx\\Vitis\\2024.1\\bin\\program_flash.bat -f bit_release\\stage3_hdmi_top_rrC_qspi_fw_rearch.mcs -flash_type mx25l25673g-spi-x1_x2_x4 -verify -frequency 3000000 -url tcp:localhost:3121"],
    stdout=out, stderr=subprocess.STDOUT,
    creationflags=subprocess.CREATE_NEW_PROCESS_GROUP)
print("PROGFLASH_REARCH_PID=", p.pid)
