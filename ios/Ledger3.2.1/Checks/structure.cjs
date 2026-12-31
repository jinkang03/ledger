"use strict";
const fs = require("node:fs"), path = require("node:path"), assert = require("node:assert/strict");
process.chdir(path.join(__dirname,".."));
const read = p=>fs.readFileSync(p,"utf8");
const walk = d=>fs.readdirSync(d,{withFileTypes:true}).flatMap(f=>{
    const file=d+"/"+f.name;
    if(["build",".git","xcuserdata",".DS_Store","__MACOSX"].includes(f.name)||f.name.startsWith("._"))return [];
    return f.isDirectory()?walk(file):[file];
});
const files = walk(".").map(p=>p.slice(2));
const swift=files.filter(p=>p.endsWith(".swift"));
const app=swift.filter(p=>p.startsWith("Ledger/")),tests=swift.filter(p=>p.startsWith("LedgerTests/"));
for(const f of files.filter(p=>p.endsWith(".json")))JSON.parse(read(f));
for(const f of files){
    assert(!/(^|\/)(seed-ledger\.json|ledger\.json|backups|\.aws|\.env)(\/|$)|\.(ipa|p12|mobileprovision|cer|key)$/.test(f),f);
}
function parse(body) {
    const tokens=body.replace(/^\s*\/\/.*$/gm,"").replace(/\/\*[\s\S]*?\*\//g,"").match(/"(?:\\.|[^"\\])*"|[{}()=,;]|[^\s{}()=,;"]+/g);
    let i=0;const take=()=>tokens[i++], expect=t=>assert.equal(take(),t,"Token "+i);
    function value(){
        let t=take();
        if(t==="{"){
            let obj={};
            while(tokens[i]!=="}"){
                let key=take();expect("=");assert(!Object.hasOwn(obj,key),"duplicate "+key);
                obj[key]=value();expect(";");
            }
            expect("}");return obj;
        }
        if(t==="("){
            let list=[];
            while(tokens[i]!==")"){list.push(value());if(tokens[i]===",")take();else break}
            expect(")");return list;
        }
        return t.startsWith('"')?JSON.parse(t):t;
    }
    const val=value();assert.equal(i,tokens.length);return val;
}
for(const [proj,ext] of [["记账",[]],["LedgerWidget",["QuickWidget"]],["LedgerFull",["QuickWidget","LedgerWatch"]]]){
    const root=proj+".xcodeproj", parsed=parse(read(root+"/project.pbxproj")),o=parsed.objects;
    for(const [id,obj] of Object.entries(o)) {
        assert.match(id,/^[A-F0-9]{24}$/);
        for(const ref of JSON.stringify(obj).match(/\b[A-F0-9]{24}\b/g)||[])assert.ok(o[ref],ref);
    }
    const project=o[parsed.rootObject],targets=project.targets.map(id=>o[id]);
    assert.deepEqual(targets.map(t=>t.name).sort(),["Ledger","LedgerTests",...ext].sort());
    const locations={};
    function visit(id,prefix){
        let obj=o[id];
        const base = obj.sourceTree==="SOURCE_ROOT"?"":prefix;
        let file=path.posix.join(base,obj.path||"");
        if(obj.children)for(const child of obj.children)visit(child,file);
        else if(obj.sourceTree!=="BUILT_PRODUCTS_DIR") {assert(fs.existsSync(file),file);locations[id]=file}
    }
    visit(project.mainGroup,"");
    const phase=(target,isa)=>target.buildPhases.map(id=>o[id]).filter(p=>p.isa===isa)
        .flatMap(p=>p.files.map(f=>o[f].fileRef));
    for(const t of targets){
        const src=phase(t,"PBXSourcesBuildPhase").map(id=>locations[id]);
        const expected=t.name==="Ledger"?app:t.name==="LedgerTests"?tests:t.name==="QuickWidget"?["Companions/Widget/QuickWidget.swift"]:["Companions/Watch/LedgerWatch.swift"];
        assert.deepEqual(src.sort(),expected.slice().sort());
        const configs=o[t.buildConfigurationList].buildConfigurations.map(id=>o[id]);
        assert.equal(configs.length,2);
        for(const config of configs){
            assert.equal(config.buildSettings.MARKETING_VERSION,"3.2.4");assert.equal(config.buildSettings.CURRENT_PROJECT_VERSION,"15");
            if(config.buildSettings.INFOPLIST_FILE)assert.ok(fs.existsSync(config.buildSettings.INFOPLIST_FILE));
            if(t.name==="Ledger")assert.equal(config.buildSettings.PRODUCT_BUNDLE_IDENTIFIER,"$(LEDGER_BUNDLE_ID)");
            if(t.name==="QuickWidget")assert.equal(config.buildSettings.PRODUCT_BUNDLE_IDENTIFIER,"$(LEDGER_BUNDLE_ID).quick");
            if(t.name==="LedgerWatch"){
                assert.equal(config.buildSettings.PRODUCT_BUNDLE_IDENTIFIER,"$(LEDGER_BUNDLE_ID).watchkitapp");
                assert.equal(config.buildSettings.INFOPLIST_KEY_WKCompanionAppBundleIdentifier,"$(LEDGER_BUNDLE_ID)");
            }
        }
        if(t.name==="Ledger"){
            const res=phase(t,"PBXResourcesBuildPhase").map(id=>locations[id]);
            assert.deepEqual(res.sort(),["Ledger/Assets.xcassets","Ledger/Engine/Planner.js","Ledger/PrivacyInfo.xcprivacy"]);
            assert.deepEqual(t.dependencies.map(d=>o[o[d].target].name).sort(),ext.slice().sort());
            const embedded=phase(t,"PBXCopyFilesBuildPhase").map(id=>o[id].path);
            assert.deepEqual(embedded.sort(),ext.map(name=>name+(name==="LedgerWatch"?".app":".appex")).sort());
        }
    }
    const scheme=read(root+"/xcshareddata/xcschemes/记账.xcscheme");
    assert.ok(scheme.includes("LedgerTests.xctest"));
    for (const m of scheme.matchAll(/ReferencedContainer = "container:([^"]+)"/g)) assert.equal(m[1],root);
    console.log("OK "+proj+" · "+targets.length+" targets · "+app.length+" iOS Swift sources · resources & embed phases");
}
let n=0;
for(const f of swift){
    const s=read(f);if(tests.includes(f))n+=(s.match(/\bfunc test\w+\s*\(/g)||[]).length;
    const code=s.replace(/"""[\s\S]*?"""|#"(?:\\.|[^"\\])*"#|"(?:\\.|[^"\\])*"|\/\/[^\n]*|\/\*[\s\S]*?\*\//g,"");
    const pairs={")":"(","]":"[","}":"{"},stack=[];
    for(const m of code.matchAll(/[()[\]{}]/g)){
        const c=m[0];
        if(Object.hasOwn(pairs,c))assert.equal(stack.pop(),pairs[c],f+" delimiter at "+code.slice(0,m.index).split("\n").length);
        else stack.push(c)
    }
    assert.equal(stack.length,0,f);
}
assert(n>=158,"Expected at least 158 XCTest methods, found "+n);
for(const cls of ["LedgerCalculatorTests","LedgerStoreTests","RegressionTests","XlsxCodecTests","IndependentAuditTests"]){
    assert.ok(tests.some(f=>read(f).includes("class "+cls)),"Missing test class "+cls);
}
assert.ok(read("Ledger/Info.plist").includes("NSFaceIDUsageDescription"));
assert.ok(read("Ledger/Info.plist").includes("<string>jizhang</string>"));
assert.ok(read("Ledger/PrivacyInfo.xcprivacy").includes("NSPrivacyTracking"));
assert.ok(fs.statSync("Ledger/Engine/Planner.js").size>1000);
assert(!read("MacBuild.sh").includes("\r"));
assert(read("Ledger/App/AppState.swift").includes("guard isLoaded, loadError == nil"));
assert.equal((read("Ledger/Intents/LedgerIntents.swift").match(/store\.appendIntent\(/g)||[]).length,4);
console.log("OK "+swift.length+" Swift files · delimiters only · "+n+" XCTest methods present across 5 suites (not executed) · no private ledgers");

const home=read("Ledger/Features/Home/HomeView.swift"), root=read("Ledger/App/RootTabView.swift");
assert.equal((root.match(/\bHomeView\(\)/g)||[]).length,1);
for(const f of app) {
    assert(!/HomeV31View|useHomeV31|PineScenicBackdrop|CycleCard\(/.test(read(f)),f);
}
assert(root.includes(".glassEffect("));
assert(read("Ledger/DesignSystem/Components.swift").includes("GlassEffectContainer("));
for(const id of ["heroBalance","allocationFlow","budgetAlert","loans","agenda","recentTx","trendChart","breakdown","pace","bigExpenses","reimbursements","netWorth"]){
    assert(home.includes("case ."+id+":"), id);
}
assert(read("Ledger/Features/Assets/AssetsTools.swift").includes("accountBalance(for:id,in:state.document,asOf:state.today)"));
console.log("OK single dashboard, 12 module branches, native glass controls and reconciliation cutoff (source checks)");

const settings=read("Ledger/Features/Settings/SettingsView.swift");
const studio=read("Ledger/Features/Settings/ThemeStudioView.swift");
const config=read("Ledger/DesignSystem/ThemeConfig.swift");
const visuals=read("Ledger/DesignSystem/Theme.swift");
const prefs=read("Ledger/App/AppState.swift");
const styles=["systemGlass","defaultAura","frostedWallpaper","minimalPaper","warmEditorial","midnightFinance","pineMist"];
const presets=["alpineMist","sunsetAmber","auroraJade","blossomDawn"];
for (const id of [...styles,...presets]) assert(config.includes('case '+id+' = "'+id+'"'),id);
for (const id of styles) assert(visuals.includes('case .'+id+':'),id);
for (const key of ["style","appearance","builtinWallpaper","usePhoto","blur","dim","cardOpacity"])
    assert(config.split('"ledger.theme.'+key+'"').length>=3, key);
assert(config.includes("LedgerTheme")&&config.includes("custom-wallpaper.jpg"));
assert(config.includes("photoAvailable && wantsPhoto"));
assert(prefs.includes("ThemePreferences.load")&&prefs.includes("ThemePreferences.save"));
assert(studio.includes("PhotosPicker(")&&studio.includes("WallpaperSettingsView()")&&studio.includes("customStyles"));
assert(settings.includes("case .personalization: return [.theme, .wallpaper, .layout]"));
const grouped=settings.split("enum SettingsItem:")[0].split("var items:")[1].split("func visible")[0];
const rows=Array.from(grouped.matchAll(/return \[([^\]]+)\]/g)).flatMap(m=>m[1].split(", ").map(r=>r.slice(1)));
assert.equal(rows.length,17);assert.equal(new Set(rows).size,17);
for(const row of rows)assert(settings.split("private func setting(_ item:")[1].includes("case ."+row+":"),row);
for(const symbol of ["WallpaperSettingsView()","ThemeStudioView()","HomeLayoutEditorSheet()","BookManager()","TrashView()","WatchInbox()","BackupHistoryView()","LanSyncView()","SecureArchiveView()","state.resetToEmpty()","appState.exportXLSXData()","appState.exportJSONData()","appState.handleIncomingFileURL","appState.backupAndReload()","appState.flushPendingSave()","ImportPreviewSheet(",".searchable("])assert(settings.includes(symbol),symbol);
assert(!settings.split("private struct LedgerStorageSettings:")[0].includes("resetToEmpty()"));
console.log("OK system default + six opt-in themes, four presets, wallpaper controls and 17 settings across four groups (source checks)");

const ledgerView=read("Ledger/Features/Ledger/LedgerListView.swift");
assert(visuals.includes("struct ThemeBackdrop: View") && visuals.includes("config.cardOpacity"));
assert(ledgerView.includes("ThemeBackdrop(config: appState.themeConfig, colorScheme: colorScheme, isListRow: true)"));
assert(ledgerView.includes("LedgerCard(padding:") && ledgerView.includes(".scrollContentBackground(.hidden)"));
const rowTextures=Array.from(ledgerView.matchAll(/\.listRowBackground\(([^\n]+)\)/g),m=>m[1]);
assert(rowTextures.filter(t=>t==="rowFill").length>=5);
assert(rowTextures.every(t=>["rowFill","Color.clear"].includes(t)));
assert(home.includes("IncomeTreeCard(") && home.includes("LoanOverviewCard("));
assert(read("Ledger/Features/Assets/AssetsView.swift").includes("IncomeTreeCard("));
console.log("OK theme-backed detail groups, controls, income tree and loan overview cards (source checks)");
