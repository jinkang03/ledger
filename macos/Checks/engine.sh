#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
for zone in Asia/Shanghai UTC America/New_York; do
  export TZ="$zone"
  echo "== $zone =="
  node --test plan.test.cjs portal.test.cjs
  node period-matrix.cjs
  node payday-matrix.cjs
done
