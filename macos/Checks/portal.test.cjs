"use strict";
// Exercise the portal embedded in the production Swift file with synthetic network replies.
const test=require("node:test");
const assert=require("node:assert/strict");
const vm=require("node:vm");
const fs=require("node:fs");
const path=require("node:path");
const server=fs.readFileSync(path.join(__dirname,"../LedgerMac/Services/LanSyncServer.swift"),"utf8");
const script=server.match(/<script>([\s\S]*?)<\/script>/)[1];
async function exercise(phase) {
    const el={msg:{style:{}},code:{value:"123456"},panel:{hidden:true},stats:{}};
    const requests=[];
    let poll=0;
    const page={
        document:{getElementById:id=>el[id]},setTimeout:fn=>fn(),
        async fetch(url,options){
            assert.equal(options.headers["X-Pair-Code"],"123456");
            requests.push(url);
            if(url==="/api/summary")return {ok:true,json:async()=>({netWorth:1,txCount:1,accountCount:1,monthLabel:"一月",monthIncome:1,monthExpense:0})};
            if(url==="/api/upload"){
                assert.equal(decodeURIComponent(options.headers["X-Filename"]),"测试.json");
                return {ok:phase!=="invalid",json:async()=>phase==="invalid"?{error:"解析失败"}:{id:"test-id"}};
            }
            assert.equal(url,"/api/status?id=test-id");
            if(phase==="closed")throw new Error("offline");
            return {ok:true,text:async()=>++poll===1?"等待 Mac 确认":phase};
        }
    };
    vm.runInNewContext(script,page);
    await page.connect();
    const input={files:[{name:"测试.json",arrayBuffer:async()=>Buffer.from("{}")}],value:"fake"};
    await page.upload(input);
    assert.equal(input.value,"");
    assert.equal(el.panel.hidden,false);
    return [el.msg.textContent,requests.length];
}
for(const [phase,msg,n] of [
    ["invalid","解析失败",2],["已取消","已取消",4],
    ["已写入","已写入",5],["写入失败，请在 Mac 查看原因","写入失败，请在 Mac 查看原因",4],
    ["closed","会话结束或超时，请在 Mac 核对结果。",3]
]) test("局域网页 · "+phase,async()=>{assert.deepEqual(await exercise(phase),[msg,n])});
