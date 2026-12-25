# The graph-change cases of finish-graph-change.test.sh: edits flow.mts in place. usage: graph-change.py <flow.mts> <case>
import sys

path, case = sys.argv[1:]
code = open(path).read()

def sub(old, new, count=1):
    global code
    assert code.count(old) >= 1, f"{case}: not in flow.mts: {old}"
    code = code.replace(old, new, count)

def insert(a, b, name):  # a new step on the edge a -> b
    sub(f".addEdge({a}, {b})", f'.addNode("{name}", () => ({{}}))\n.addEdge({a}, "{name}")\n.addEdge("{name}", {b})')

if case == "after":
    insert('"wait_report"', '"check_report"', "security")
elif case == "before":
    insert("START", '"wait_report"', "lint")
elif case == "field":
    sub("graph: field<number>(),", "graph: field<number>(),\n\trisk: field<string>(),")
elif case == "renamed":
    sub('"wait_report"', '"wait_for_report"', -1)
elif case == "removed":
    start = code.index('.addNode("wait_report"')
    code = code[:start] + code[code.index('.addNode("check_report"'):]
    sub('.addEdge(START, "wait_report")', '.addEdge(START, "check_report")')
    sub('.addEdge("wait_report", "check_report")', "")
    sub('.addEdge("launch_review", "wait_report")', '.addEdge("launch_review", END)')
    sub('"wait_report"', "END", -1)
elif case == "question":
    sub('id: interrupt<string, string>("report")', 'id: (interrupt<string, string>("new?"), interrupt<string, string>("report"))')
elif case == "ended":
    sub('s.closed ? END : "wait_report"', "END")
elif case != "unchanged":
    sys.exit(f"unknown case {case}")
open(path, "w").write(code)
