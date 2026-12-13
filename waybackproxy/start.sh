#!/bin/sh
# Writes config.json from the environment, then starts the proxy.
# WAYBACK_DATE: YYYYMMDD, YYYYMM or YYYY. It can also be changed live at
# http://web.archive.org while using the proxy (until the next restart).
set -eu
python3 - <<EOF
import json
c = json.load(open("config.json"))
c.update(HOST="", LISTEN_PORT=8183, DATE="${WAYBACK_DATE:-20011025}",
         DATE_TOLERANCE=${WAYBACK_TOLERANCE:-365}, QUICK_IMAGES=False,
         WAYBACK_API=True, SILENT=True, SETTINGS_PAGE=True)
json.dump(c, open("config.json", "w"), indent=4)
EOF
exec python3 -u waybackproxy.py
