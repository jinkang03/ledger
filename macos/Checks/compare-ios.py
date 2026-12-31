"""Compare desktop business code to the sibling iOS 3.2.1 source without opening any ledger."""
from pathlib import Path
import sys, hashlib

base = Path(__file__).resolve().parents[1]
mac = base / "LedgerMac"
ios = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else base.parent / "ios" / "Ledger3.2.1" / "Ledger"

def verify(path, source, target):
    if source != target:
        raise SystemExit("Mismatch " + path)
    print("PASS", path, hashlib.sha256(source).hexdigest())

for path in ("Models/LedgerModels.swift","Engine/LedgerCalculator.swift","Engine/IncomePlan.swift","Store/XlsxCodec.swift","Engine/Planner.js"):
    folder = "Resources" if path.endswith(".js") else "Core"
    verify(path,(ios/path).read_bytes(),(mac/folder/Path(path).name).read_bytes())

plan = (mac/"Core/FinancePlan.swift").read_text()
start = plan.index("        #if LEDGER_TESTING")
end = plan.index("        return try? String(contentsOf:",start)
release = plan[:start]+plan[plan.index("\n",plan.index("        #else",start))+1:plan.index("        #endif",start)]+plan[end:]
verify("Engine/FinancePlan.swift (release)",(ios/"Engine/FinancePlan.swift").read_bytes(),release.encode())

store = (mac/"Core/LedgerStore.swift").read_text()
start = store.index("        #if LEDGER_TESTING")
end = store.index("        #endif\n",start) + len("        #endif\n")
store = store[:start]+"        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]\n"+store[end:]
store = store.replace("let dir = baseDirectory ?? BookDirectoryManager.defaultRootDirectory","let dir = baseDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!")
verify("Store/LedgerStore.swift (except local path)",(ios/"Store/LedgerStore.swift").read_bytes(),store.encode())

