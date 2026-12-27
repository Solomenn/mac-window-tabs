#!/bin/bash
cd "$(dirname "$0")/.."
bash ci/top.sh; mkdir -p shots/m0; mv shots/top* shots/m0/
MARGIN=true bash ci/top.sh
# 第 5 次：看同组两个窗口的大小
