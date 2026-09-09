import subprocess, os, sys
os.chdir(r"C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi")
with open("enum_viol.log", "w") as out:
    rc = subprocess.call(
        ["cmd", "/c", "set PROCESSOR_ARCHITECTURE=AMD64&& D:\\Xilinx\\Vivado\\2024.1\\bin\\vivado.bat -mode batch -source tools\\enum_viol.tcl -notrace"],
        stdout=out, stderr=subprocess.STDOUT)
print("ENUM_RC=", rc)
