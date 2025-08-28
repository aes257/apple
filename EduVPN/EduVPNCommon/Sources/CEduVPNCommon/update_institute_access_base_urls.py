import json

in_file = open("eduvpn-common/internal/discovery/server_list.json", "r")
out_file = open("../EduVPNCommon/InstituteAccessBaseURLs.swift", "w")

content = in_file.read()
data = json.loads(content)
filtered = filter(lambda x: x["server_type"] == "institute_access", data["server_list"])

out_file.write("internal struct InstituteAccessBaseURLs {\n")
out_file.write("    static let baseURLStrings = [\n")
for item in filtered:
    out_file.write("        \"" + item["base_url"] + "\",\n")
out_file.write("    ]\n")
out_file.write("}\n")
in_file.close()
out_file.close()
