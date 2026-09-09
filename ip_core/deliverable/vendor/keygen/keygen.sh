#!/usr/bin/env bash
# keygen.sh -- TridentVision license key 生成（厂商内部专用，严禁外传）
# 用法: ./keygen.sh <96bit指纹hex>        （正式路径：客户板上读出 FP0:FP1:FP2 拼接）
#       ./keygen.sh --dna <57bitDNAhex>   （离线预知 DNA 时用）
HERE="$(cd "$(dirname "$0")" && pwd)"
if [ $# -eq 0 ]; then
  echo "用法: $0 <96bit指纹hex>   或   $0 --dna <57bitDNAhex>" >&2
  exit 1
fi
if [ "$1" == "--dna" ]; then
  python3 "$HERE/prf_ref.py" --dna "$2"
else
  python3 "$HERE/prf_ref.py" --fp "$1"
fi
