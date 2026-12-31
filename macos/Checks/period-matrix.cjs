"use strict";
const {calculateLedger}=require("../LedgerMac/Resources/Planner.js");
const assert=require("node:assert/strict");
const fmt=(n)=>String(n).padStart(2,"0");
let count=0;
for(let y=2025;y<=2028;y++) for(let m=1;m<=12;m++) for(const d of [1,15,28]){
    const today=y+"-"+fmt(m)+"-"+fmt(d), now=today.slice(0,7);
    for(const kind of ["expense","transfer","income"])for(const account of ["a","b"]){
        const x={today,plan:{salary:15,bonus:28,accounts:["a"],useCustomAccounts:true},
            accounts:[{id:"a",initial:100000},{id:"b",initial:50000}],transactions:[],
            rules:[{id:"x",title:"周期测试",enabled:true,kind,account,to:account==="a"?"b":"a",
                day:31,cents:1234,startMonth:"2024-11",states:{"2024-12":"skipped","2025-02":"confirmed"}}]};
        const result=JSON.parse(calculateLedger(x));
        const expected=[];
        for(let i=0;i<=(y-2024)*12+m-11;i++){
            const date=new Date(Date.UTC(2024,11+i,0)).toISOString().slice(0,10);
            if(!x.rules[0].states[date.slice(0,7)])expected.push(date);
        }
        assert.deepEqual(result.scheduled.filter(b=>b.month<=now).map(b=>b.date),expected);
        assert.equal(result.upcomingMonthFixed,kind==="expense"&&now!=="2025-02"?1234:0);
        assert.equal(result.reserve,kind!=="income"&&account==="a"?1234*expected.filter(z=>z<result.nextDate).length:0);
        assert.equal(new Set(result.scheduled.map(b=>b.id)).size,result.scheduled.length);
        count++;
    }
}
console.log("PASS "+count+" calendar, rule-kind and account combinations");
