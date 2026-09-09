import subprocess, os
os.chdir(r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi")
out = open("qspi_prep2.log", "w")
p = subprocess.Popen(
    ["cmd", "/c", "set PROCESSOR_ARCHITECTURE=AMD64&& D:\\Xilinx\\Vivado\\2024.1\\bin\\vivado.bat -mode batch -source tools\\qspi_prep2.tcl"],
    stdout=out, stderr=subprocess.DEVNULL,
    creationflags=subprocess.CREATE_NEW_PROCESS_GROUP)
print("QSPI_PREP2_PID=", p.pid)
