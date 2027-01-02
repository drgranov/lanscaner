"""Offline MCP protocol tests. No valid device actions or access to user inventory."""
import json
import subprocess
import sys

def request(i, method, **params):
    return json.dumps(dict(jsonrpc="2.0", id=i, method=method, params=params))

messages = [
    request(1, "initialize", protocolVersion="2025-06-18"),
    '{"jsonrpc":"2.0","method":"notifications/initialized"}',
    request("tools", "tools/list"),
    request(3, "tools/call", name="open_panel", arguments={"panel": "shell", "id": "fake"}),
    request(4, "tools/call", name="list_devices", arguments={"offset": -1}),
    request(5, "tools/call", name="status", arguments={"path": "fake"}),
    request(6, "tools/call", name="unknown"),
    "{", request(8, "ping"),
    request(9, "tools/call", name="launch_app", arguments={"path":"fake"}),
    request(10, "tools/call", name="refresh_devices", arguments={"force":True}),
    request(12, "tools/call", name="list_unidentified", arguments={"includeHidden":True}),
    request(13, "tools/call", name="database_status", arguments={"refresh":True}),
    request(14, "tools/call", name="list_private_devices", arguments={"link":True}),
    request(11, "tools/call", name="scan_network", arguments={"target":"fake"}),
]
bad = [("monitor_network", {"minutes": n}) for n in [True, 2, -1, "1", 1.5]]
bad += [("set_device_name", {"id":"x","name":"a\nb"}), ("device_history", {}),
        ("compare_scans", {"older":"bad"}), ("export_csv", {"path":"/tmp/test"}),
        ("update_database", {"url":"fake"})]
bad += [("check_services",{"id":"x","profile":"unknown"}),("service_history",{}),("check_services",{"id":"x","profile":"router","port":42})]
messages.extend(request(i,"tools/call",name=name,arguments=args) for i,(name,args) in enumerate(bad,20))
raw = subprocess.run([sys.argv[1]], input="\n".join(messages)+"\n", text=True,
                     capture_output=True, check=True, timeout=10)
answers = list(map(json.loads, raw.stdout.splitlines()))
assert [a["id"] for a in answers] == [1, "tools", 3, 4, 5, 6, None, 8, 9, 10, 12, 13, 14, 11]+list(range(20,20+len(bad)))
assert answers[0]["result"]["protocolVersion"] == "2025-06-18"
assert [t["name"] for t in answers[1]["result"]["tools"]] == ["launch_app", "refresh_devices", "scan_network", "status", "list_devices", "list_unidentified", "database_status", "list_private_devices", "open_panel", "compare_scans", "device_history", "update_database", "set_device_name", "export_csv", "monitor_network", "check_services", "service_history"]
assert all(a["result"]["isError"] for a in answers[2:6])
assert answers[6]["error"]["code"] == -32700 and answers[7]["result"] == {}
print("PASS MCP protocol, validation and recovery")

assert all(a["result"]["isError"] for a in answers[8:])
assert all(not t["annotations"]["readOnlyHint"] for t in answers[1]["result"]["tools"][:3])
print("PASS MCP local inventory command boundaries")

assert answers[1]["result"]["tools"][5]["annotations"]["readOnlyHint"]
assert answers[1]["result"]["tools"][6]["annotations"]["readOnlyHint"]
assert answers[0]["result"]["serverInfo"]["version"] == "0.8.0"
print("PASS MCP database status schema, version and argument rejection")
print("PASS MCP unidentified schema and read-only hint")
assert answers[1]["result"]["tools"][7]["annotations"]["readOnlyHint"]
print("PASS MCP private MAC filter is read only")
assert [t["annotations"]["readOnlyHint"] for t in answers[1]["result"]["tools"][9:]] == [True,True,False,False,False,False,False,True]
print("PASS MCP six inventory commands, argument limits and annotations")
