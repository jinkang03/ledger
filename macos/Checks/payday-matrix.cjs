"use strict";
const assert = require("node:assert/strict");
const {calculateLedger} = require("../LedgerMac/Resources/Planner.js");
const oneDay = 86400000;
const date = ms => new Date(ms).toISOString().slice(0,10);
const first = Date.UTC(2024,0,1), stop = Date.UTC(2029,0,1);
let count = 0;
for (const frequency of ["once","twice","irregular"]) {
    // Independent reference: visit every day, counting a short month's last day only once.
    const boundaries = [];
    for (let t = first-32*oneDay; t <= stop+32*oneDay; t += oneDay) {
        const d = new Date(t).getUTCDate(), monthEnd = new Date(t+oneDay).getUTCDate() === 1;
        if (frequency === "irregular" ? d === 1 : monthEnd || (frequency === "twice" && [1,15,29,30].includes(d))) {
            boundaries.push(t);
        }
    }
    let i = 0;
    for (let t = first; t < stop; t += oneDay) {
        while (boundaries[i+1] <= t) i++;
        const today = date(t);
        const payment = {date:today, kind:"transfer", account:"a", to:"b", include:true, cents:8765};
        const result = JSON.parse(calculateLedger({
            today, plan:{frequency,salary:31,bonus:30,extraDays:[1,15,29],reserve:10001},
            accounts:[{id:"a",initial:100000},{id:"b",initial:50000,savingsOnly:true}],
            transactions:[payment,{...payment,planned:true},{...payment,include:false},{...payment,date:date(t+oneDay)}],
            rules:[]
        }));
        const days = (boundaries[i+1]-t)/oneDay;
        const expected = 100000-8765-10001;
        assert.deepEqual(
            [result.start,result.end,result.nextDate,result.days,result.available,result.daily],
            [date(boundaries[i]),date(boundaries[i+1]-oneDay),date(boundaries[i+1]),days,expected,Math.floor(expected/days)],
            frequency+" "+today
        );
        count++;
    }
}
assert.equal(count,5481);
console.log("PASS "+count+" daily payday, balance, reserve and daily allowance combinations (2024-2028)");
