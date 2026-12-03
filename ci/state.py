# 测试用：读 /tmp/windowtabs-state.json，打印某个标题的标签中心点（以主屏幕左上角为原点）
# 用法：python3 ci/state.py tab 标题      → 打印 "x y"
#       python3 ci/state.py count 标题    → 打印这个标题所在组的标签个数
import json
import sys

state = json.load(open("/tmp/windowtabs-state.json"))
cmd, title = sys.argv[1], sys.argv[2]
for g in state["groups"]:
    for t in g["tabs"]:
        if t["title"] == title:
            if cmd == "tab":
                print(int(t["x"] + t["w"] / 2), int(t["y"] + t["h"] / 2))
            else:
                print(len(g["tabs"]))
            sys.exit(0)
print("0 0" if cmd == "tab" else 0)
