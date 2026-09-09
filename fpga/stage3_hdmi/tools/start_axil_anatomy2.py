import subprocess, os
os.chdir(r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi")
out = open("axil_anatomy2.log", "w")
p = subprocess.Popen(
    ["cmd", "/c", "set PROCESSOR_ARCHITECTURE=AMD64&& D:\\Xilinx\\Vivado\\2024.1\\bin\\vivado.bat -mode batch -source tools\\axil_anatomy2.tcl"],
    stdout=out, stderr=subprocess.DEVNULL,
    creationflags=subprocess.CREATE_NEW_PROCESS_GROUP)
print("AXIL_ANATOMY_PID=", p.pid)
