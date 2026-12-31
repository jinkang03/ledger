const {test}=require("node:test");
const assert=require("node:assert/strict");
const {calculateLedger,allocationProposal}=require("../LedgerMac/Resources/Planner.js");
function data(){
    return {today:'2026-12-15',budget:0,
        plan:{salary:15,bonus:28,accounts:[],reserve:0,firstLimit:0,secondLimit:0,loans:[],pockets:[],distributions:[]},
        accounts:[{id:"a",initial:245000},{id:"b",initial:0,credit:true}],transactions:[],
        rules:[{id:'m',title:"月供",day:20,cents:180000,account:'a',enabled:true,kind:'expense'}]};
}
function run(x){return JSON.parse(calculateLedger(JSON.stringify(x)))}
const tx=(args={})=>({kind:"expense",stats:true,date:"2026-12-15",cents:1000,category:"餐饮",include:true,account:"a",...args});
test("发薪日起含当日 13 天与月供",()=>{
    let p=run(data());assert.deepEqual([p.start,p.end,p.days,p.daily,p.reserve,p.available],["2026-12-15","2026-12-27",13,5000,180000,65000]);
});
test("已还款不重复预留",()=>{
    let x=data();x.rules[0].handled="2026-12";x.today="2026-12-20";x.transactions=[tx({fixed:"m",cents:180000})];
    let p=run(x);assert.equal(p.available,65000);assert.equal(p.reserve,0);assert.equal(p.spent,0);
});
test("跨年绩效周期",()=>{let x=data();x.today="2026-12-28";let p=run(x);assert.deepEqual([p.end,p.days],["2027-01-14",18])});
test("28号至下月工资日前的还款日",()=>{let x=data();x.today="2026-12-28";x.rules[0].day=5;x.rules[0].handled="2026-12";assert.equal(run(x).reserve,180000)});
test("次月1日属于上月绩效期",()=>{let x=data();x.today="2027-01-01";assert.equal(run(x).start,"2026-12-28")});
test("短月末和闰年",()=>{for(const y of [2027,2028]){let x=data();x.plan.bonus=31;x.rules[0].day=31;x.today=y+"-02-20";
    let p=run(x);assert.equal(p.scheduled[0].date, y+"-02-"+(y===2027?28:29));assert.equal(p.days,y===2027?8:9)}});
test("阶段限额及两笔同额开销",()=>{let x=data();x.plan.firstLimit=20000;x.transactions=[tx(),tx()];
    let p=run(x);assert.equal(p.spent,2000);assert.equal(p.available,18000);assert.equal(p.daily,1384)});
test("已预留与余额不足",()=>{let x=data();x.plan.reserve=95000;let p=run(x);assert.equal(p.available,-30000);assert.equal(p.daily,0)});
test("仅影响余额的平账",()=>{let x=data();x.transactions=[tx({stats:false})];let p=run(x);assert.equal(p.spent,0);assert.equal(p.balance,244000)});
test("备忘不改变余额",()=>{let x=data();x.transactions=[tx({include:false})];assert.equal(run(x).balance,245000)});
test("预计及未来收入不提前计入",()=>{let x=data();x.transactions=[tx({kind:"income",category:"绩效",date:"2026-12-28"})];assert.equal(run(x).balance,245000)});
test("退款保留负净支出",()=>{let x=data();x.transactions=[tx({kind:'income',offset:'购物',cents:1050})];let p=run(x);
    assert.deepEqual(p.daysByDate[x.today],{income:0,expense:-1050});assert.equal(p.balance,246050)});
test("内部转账不重复扣款",()=>{let x=data();x.plan.accounts=["a","b"];x.transactions=[tx({kind:"transfer",to:"b"})];assert.equal(run(x).balance,245000)});
test("排除未参与预算的账户和对应预留",()=>{let x=data();x.plan.accounts=["b"];let p=run(x);assert.equal(p.reserve,0);assert.equal(p.balance,0)});
test("只记录已到账工资",()=>{let x=data();x.transactions=[tx({kind:"income",category:"工资"})];assert.equal(run(x).alerts.length,0)});
test("高支出与预算预警",()=>{let x=data();x.budget=900;x.transactions=[tx({date:"2026-11-01"}),tx({cents:30000})];
    assert.equal(run(x).projection,62000);assert.equal(run(x).alerts.length,3)});
test("车辆费用单独统计",()=>{let x=data();x.transactions=[tx(),tx({category:"汽车油费"})];assert.deepEqual(run(x).vehicle,{"汽车油费":1000})});
test("独立储蓄目标",()=>{let x=data();x.plan.pockets=[{id:"one",target:1000000,monthly:100000,entries:[{cents:650000},{cents:-50000}]}];
    let g=run(x).goals[0];assert.deepEqual([g.value,g.gap,g.periods,g.end],[600000,400000,4,"2027-04-15"])});
const loan={name:"分期",account:"a",id:"car",principal:200000,installment:101000,apr:1200,term:2,start:"2026-12-01",day:20};
test("月供本金和利息",()=>{let x=data();x.rules=[];x.plan.loans=[loan];let l=run(x).loans[0];assert.equal(l.interest,3010);
    assert.equal(l.items[1].cents,102010);assert.equal(l.remaining,200000);assert.equal(run(x).reserve,101000)});
test("实际还款更新剩余本金",()=>{let x=data();x.rules=[];x.today="2026-12-20";x.plan.loans=[loan];x.transactions=[tx({payment:"car-0",cents:101000})];
    let l=run(x).loans[0];assert.equal(l.remaining,101000);assert.equal(l.done,1);assert.equal(l.paidInterest,2000);assert.equal(run(x).reserve,0)});
test("资金分配原始占比和上限",()=>{let args={amount:500000,rules:[{percent:false,value:180000},{percent:true,value:3000},{percent:true,value:5500}]};
    assert.deepEqual(JSON.parse(allocationProposal(JSON.stringify(args))),{amounts:[180000,150000,170000],remaining:0})});
test("1000 组分配守恒，金额精确到分",()=>{for(let i=1;i<=1000;i++){let args={amount:137*i,rules:[{percent:true,value:3333},{percent:false,value:1000}]};
    let q=JSON.parse(allocationProposal(JSON.stringify(args)));assert.equal(q.remaining+q.amounts[0]+q.amounts[1],args.amount);assert.ok(q.remaining>=0)}});
test("五万笔模拟流水累计",()=>{let x=data();x.transactions=Array.from({length:50000},()=>tx({cents:1}));assert.equal(run(x).spent,50000)});

test("尚未处理的本月5日及次月5日都需预留",()=>{
    const x=data();x.today="2026-12-28";x.rules[0].day=5;
    const p=run(x);
    assert.equal(p.reserve,360000);
    assert.deepEqual(p.scheduled.slice(0,2).map(t=>t.date),["2026-12-05","2027-01-05"]);
});
test("全年每日发薪周期首尾相接，包含闰年",()=>{
    const x=data();
    for(let d=Date.UTC(2027,0,1);d<Date.UTC(2029,0,1);d+=86400000) {
        x.today=new Date(d).toISOString().slice(0,10);
        let p=run(x);
        assert.ok(p.start<=x.today && p.end>=x.today);
        assert.equal(p.days,(Date.parse(p.end)-d)/86400000+1);
    }
});

// MARK: - 3.0.1 / Phase 1 Regression Tests (Sec 02 & Sec 03)

test("3.0.1-B 跨月跨年未核对固定账单继续预留并标为上期未核对",()=>{
    const x=data();
    x.today="2026-12-31";
    const before=run(x);
    assert.equal(before.available,65000);
    x.today="2027-01-01";
    const after=run(x);
    assert.equal(after.reserve,180000);
    assert.equal(after.available,65000);
    assert.equal(after.days,14);
    assert.equal(after.daily,4642);
    const overdueBill=after.scheduled.find(b=>b.date==="2026-12-20");
    assert.ok(overdueBill && overdueBill.overdue===true,"2026-12-20 bill must stay in scheduled with overdue=true");
});

test("3.0.1-C 内部定期转账预留为 0 但仍保留在待办提醒中",()=>{
    const x=data();
    x.accounts=[{id:"a",initial:245000},{id:"other",initial:0}];
    x.plan.accounts=["a","other"];
    x.rules=[{id:"m",title:"转还款卡",day:20,cents:180000,account:"a",to:"other",enabled:true,kind:"transfer"}];
    const p=run(x);
    assert.equal(p.reserve,0);
    assert.equal(p.available,245000);
    assert.ok(p.scheduled.length>=1,"internal transfer reminder must remain visible");
    assert.equal(p.scheduled[0].date,"2026-12-20");
    assert.equal(p.scheduled[0].deductsReserve,false);
});

test("3.0.1-D 上阶段消费本阶段退款默认硬上限不放大，开启开关后可释放额度",()=>{
    const x=data();
    x.plan.firstLimit=50000;
    x.transactions=[
        tx({date:"2026-12-12",category:"购物",cents:10000}),
        tx({date:"2026-12-15",kind:"income",category:"退款",offset:"购物",origDate:"2026-12-12",cents:10000})
    ];
    const hardCap=run(x);
    assert.equal(hardCap.available,50000);
    assert.equal(hardCap.priorPhaseRefundCredit,10000);
    x.plan.refundRestoresPhaseCap=true;
    const restored=run(x);
    assert.equal(restored.available,60000);
});

test("3.0.1-E 月初仅付一次固定房租不按日均线性外推",()=>{
    const x=data();
    x.today="2027-01-01";
    x.budget=300000;
    x.rules=[];
    x.transactions=[tx({date:"2027-01-01",category:"房租",fixed:"rent",cents:180000})];
    const p=run(x);
    assert.equal(p.projection,180000);
    assert.ok(!p.alerts.some(a=>a.includes("超出总预算")),"should not falsely alert over-budget");
});

test("3.0.1-F 仅余额平账的工资记录不消除未匹配工资提醒",()=>{
    const x=data();
    x.transactions=[tx({kind:"income",category:"工资",stats:false,cents:2000})];
    const p=run(x);
    assert.ok(p.alerts.some(a=>a.includes("尚未匹配到工资收入")),"balance-only salary must not clear salary alert");
});

test("3.0.1-G 仅有一个完整历史月时按有效样本月数计算均值且不误报超25%",()=>{
    const x=data();
    x.transactions=[tx({date:"2026-11-15",cents:90000}),tx({date:"2026-12-15",cents:25000})];
    const p=run(x);
    assert.equal(p.average,90000);
    assert.equal(p.averageMonths,1);
    assert.equal(p.projection,51667);
    assert.ok(!p.alerts.some(a=>a.includes("25%")),"should not falsely alert >25% against single 900 month");
});

test("3.0.1-I 发薪同日账单默认单列风险，开启同日优先后计入预留",()=>{
    const x=data();
    x.rules=[{id:"m",title:"月供",day:28,cents:180000,account:"a",enabled:true,kind:"expense"}];
    const def=run(x);
    assert.equal(def.reserve,0);
    assert.equal(def.sameDayReserve,180000);
    assert.equal(def.available,245000);
    x.plan.reserveSameDayPaydayBills=true;
    const strict=run(x);
    assert.equal(strict.reserve,180000);
    assert.equal(strict.available,65000);
});

test("3.0.1-J 显式指定账户清空后提醒重选，不把未选储蓄卡当生活费",()=>{
    const x=data();
    x.accounts=[{id:"a",initial:245000},{id:"other",initial:1000000}];
    x.plan.useCustomAccounts=true;
    x.plan.accounts=[];
    const p=run(x);
    assert.equal(p.needsAccountReselect,true);
    assert.equal(p.balance,0);
    assert.ok(p.alerts.some(a=>a.includes("参与计算的账户")));
});

test("3.0.1-3.3 按期状态支持确认与跳过且不把更早历史补成逾期",()=>{
    const x=data();
    x.today="2027-01-01";
    x.rules=[{id:"m",title:"月供",day:20,cents:180000,account:"a",enabled:true,kind:"expense",startMonth:"2026-12",states:{}}];
    const p1=run(x);
    assert.equal(p1.reserve,180000);
    assert.ok(!p1.scheduled.some(b=>b.date.startsWith("2026-11")),"must not backfill 2026-11 before startMonth");
    x.rules[0].states={"2026-12":"skipped"};
    const p2=run(x);
    assert.equal(p2.reserve,0);
    assert.equal(p2.available,245000);
});

test("3.0.1-3.8 手机维修不误计入车辆费用",()=>{
    const x=data();
    x.transactions=[tx({category:"手机维修",cents:20000}),tx({category:"汽车油费",cents:30000})];
    const p=run(x);
    assert.equal(p.vehicle["手机维修"],undefined);
    assert.equal(p.vehicle["汽车油费"],30000);
});

test("3.1.1 跨第二个月原期未核对仍预留，跳过相邻月份互不影响",()=>{
    const x=data(), r=x.rules[0]; r.startMonth="2026-12";
    r.states={"2027-01":"skipped","2027-02":"skipped"};
    for(const today of ["2027-01-31","2027-02-01"]){
        x.today=today;
        const p=run(x);
        assert.equal(p.reserve,180000); assert.equal(p.available,65000);
        assert.deepEqual(p.scheduled.filter(b=>b.overdue).map(b=>b.month),["2026-12"]);
    }
    r.states["2026-12"]="confirmed"; assert.equal(run(x).reserve,0);
});
test("3.1.1 没有起始月的旧规则只追踪明确记录的更早逾期",()=>{
    const x=data(); x.rules[0].states={"2026-06":"overdue","2026-07":"pending","2026-11":"confirmed"};
    const p=run(x); assert.deepEqual(p.scheduled.filter(b=>b.overdue).map(b=>b.month),["2026-06","2026-07"]);
    assert.equal(p.reserve,540000);
});
test("3.1.1 转至本人非参与账户，只减可用资金，不计月度待付支出",()=>{
    const x=data(); x.plan.accounts=["a"]; x.rules[0].kind="transfer"; x.rules[0].to="b";
    const p=run(x); assert.equal(p.reserve,180000); assert.equal(p.upcomingMonthFixed,0);
});
test("3.1.1 全账本待付包含非参与账户的支出，但不增加参与资金预留",()=>{
    const x=data(); x.plan.accounts=["a"]; x.rules[0].account="b";
    assert.equal(run(x).reserve,0); assert.equal(run(x).upcomingMonthFixed,180000);
});
test("3.1.1 同月已到期的支出仍在待付中，开销预测不重复加入已知待付",()=>{
    const x=data(); x.today="2026-12-21"; x.rules[0].startMonth="2026-12";
    const p=run(x); assert.equal(p.upcomingMonthFixed,180000); assert.equal(p.projection,0);
    x.rules[0].states={"2026-12":"skipped"}; assert.equal(run(x).upcomingMonthFixed,0);
});
test("3.1.1 2 月月末夹紧，已跳过或已确认月份不重复，收入不计待付",()=>{
    const x=data(); x.today="2028-04-18";
    Object.assign(x.rules[0],{day:31,startMonth:"2028-01",states:{"2028-01":"confirmed","2028-03":"skipped"}});
    assert.deepEqual(run(x).scheduled.filter(b=>b.overdue).map(b=>b.date),["2028-02-29"]);
    x.rules[0].kind="income"; const p=run(x); assert.equal(p.upcomingMonthFixed,0); assert.equal(p.reserve,0);
});
test("3.1.2 独立储蓄计划按 today 截断，未来存入不提前计入进度",()=>{
    const x=data(); x.today="2026-12-15";
    x.plan.pockets=[{id:"pk-1",name:"应急金",target:100000,monthly:10000,entries:[
        {id:"e1",date:"2026-12-10",cents:30000},
        {id:"e2",date:"2026-12-20",cents:40000}
    ]}];
    const p=run(x);
    assert.equal(p.goals[0].value,30000);
    assert.equal(p.goals[0].gap,70000);
});
test("3.1.2-A1 已确认账单关联流水被设为不计入后，引擎仍保留预留不虚增可花",()=>{
    const x=data(); x.today="2026-12-20";
    x.rules[0].startMonth="2026-12";
    x.rules[0].states={"2026-12":"confirmed"};
    x.rules[0].handled="2026-12";
    x.transactions=[{id:"recurring-m-2026-12",kind:"expense",date:"2026-12-20",category:"住房",
        include:false,planned:false,account:"a",stats:false,payment:"",fixed:"m",offset:"",to:"",cents:180000}];
    const p=run(x);
    assert.equal(p.balance,245000);
    assert.equal(p.reserve,180000);
    assert.equal(p.available,65000);
});
test("3.1.2-A2 固定支出与贷款关联退款只冲抵固定净支出，不放大日常阶段额度",()=>{
    const x=data(); x.today="2026-12-20";
    x.accounts[0].initial=500000;
    x.plan.firstLimit=50000;
    x.rules[0].cents=100000;
    x.rules[0].startMonth="2026-12";
    x.rules[0].states={"2026-12":"confirmed"};
    x.transactions=[
        {id:"recurring-m-2026-12",kind:"expense",date:"2026-12-20",category:"住房",include:true,planned:false,account:"a",stats:true,payment:"",fixed:"m",offset:"",to:"",cents:100000},
        {id:"food",kind:"expense",date:"2026-12-20",category:"餐饮",include:true,planned:false,account:"a",stats:true,payment:"",fixed:"",offset:"",to:"",cents:30000},
        {id:"refund",kind:"income",date:"2026-12-20",category:"退款",include:true,planned:false,account:"a",stats:true,payment:"",fixed:"",offset:"住房",refundFor:"recurring-m-2026-12",origDate:"2026-12-20",origFixed:true,to:"",cents:20000}
    ];
    const p=run(x);
    assert.equal(p.balance,390000);
    assert.equal(p.fixedSpent,80000);
    assert.equal(p.variableSpent,30000);
    assert.equal(p.spent,30000);
    assert.equal(p.available,20000);
});
test("3.1.2-A1-1 改期至未来的固定账单到期后不再重复预留双扣",()=>{
    const x=data(); x.today="2026-12-20";
    x.rules[0].startMonth="2026-12";
    x.rules[0].states={"2026-12":"pending"};
    x.transactions=[{id:"recurring-m-2026-12",kind:"expense",date:"2026-12-20",category:"住房",
        include:true,planned:false,account:"a",stats:true,payment:"",fixed:"m",offset:"",to:"",cents:180000}];
    const p=run(x);
    assert.equal(p.balance,65000);
    assert.equal(p.reserve,0);
    assert.equal(p.available,65000);
});
test("3.1.2-R3-1 带随机后缀的提前确认固定账单仍归属目标账期",()=>{
    const x=data(); x.today="2026-12-28";
    x.rules[0].day=25;
    x.rules[0].startMonth="2026-12";
    x.rules[0].states={"2026-12":"pending","2027-01":"confirmed"};
    x.transactions=[
        {id:"recurring-m-2027-01",kind:"expense",date:"2026-12-28",category:"住房",
         include:false,planned:false,account:"a",stats:false,payment:"",fixed:"m",offset:"",to:"",cents:180000},
        {id:"recurring-m-2027-01-a1b2c3",kind:"expense",date:"2026-12-28",category:"住房",
         include:true,planned:false,account:"a",stats:true,payment:"",fixed:"m",offset:"",to:"",cents:180000}
    ];
    const dec=run(x);
    // 2027-01 suffixed early tx must NOT settle 2026-12 overdue bill
    assert.equal(dec.balance,65000);
    assert.equal(dec.reserve,180000);
    assert.ok(dec.scheduled.some(s=>s.month==="2026-12" && s.overdue));
    // And in 2027-01 (with 2026-12 skipped), 2027-01 is already settled by the suffixed tx
    x.today="2027-01-05";
    x.rules[0].states={"2026-12":"skipped","2027-01":"pending"};
    const jan=run(x);
    assert.equal(jan.reserve,0);
});
test("3.1.2-P1-1 贷款与固定账单 7 组基线核验（含单建/双建/暂停/确认/手记/取消计入）",()=>{
    const loan = {id:'l',name:'车贷月供',principal:2160000,apr:0,term:12,start:'2026-12-20',day:20,account:'a',installment:180000};
    const rule = {id:'r',title:'车贷月供',account:'a',kind:'expense',enabled:true,day:20,cents:180000,startMonth:'2026-12'};
    const paid = {id:'payment-l-0',account:'a',kind:'expense',date:'2026-12-20',category:'贷款还款',cents:180000,include:true,stats:true,payment:'l-0'};
    const manual = {...paid,id:'manual',payment:''};
    const linked = {...manual,id:'manual',payment:'l-0'};
    const cases = [
        ['只建贷款',[],[],['loan',2450,1800,650,0]],
        ['另建固定支出',[rule],[],['expense,loan',2450,3600,-1150,0]],
        ['暂停多建的固定规则',[{...rule,enabled:false}],[],['loan',2450,1800,650,0]],
        ['到期确认一次',[],[paid],['',650,0,650,1]],
        ['仅手记普通支出',[],[manual],['loan',650,1800,-1150,0]],
        ['关联已有支出不重复扣款',[],[linked],['',650,0,650,1]],
        ['手记后又确认',[],[manual,paid],['',-1150,0,-1150,1]],
        ['还款取消计入',[],[{...paid,include:false}],['loan',2450,1800,650,0]]
    ];
    for (const [name,rules,transactions,expected] of cases) {
        const p = run({
            today: transactions.length ? '2026-12-20' : '2026-12-15',
            accounts: [{id:'a',initial:245000}],
            plan: {salary:15,bonus:28,loans:[loan]},
            transactions,
            rules
        });
        const kinds = p.scheduled.filter(v=>v.month==='2026-12').map(v=>v.kind).sort().join(',');
        assert.deepEqual([kinds,p.balance/100,p.reserve/100,p.available/100,p.loans[0].done], expected, name);
    }
});
test("3.1.2-P3-1 贷款锁定历史期次后改利率，首期利息100本金1700不变、第二期利息41.50",()=>{
    const loan = {
        id:'loan10k', name:'测试分期', principal:1000000, installment:180000, apr:600,
        term:6, start:'2026-12-20', day:20, account:'a',
        lockedHistory:[{index:0, date:'2026-12-20', principal:170000, interest:10000, cents:180000, account:'a', estimated:true}]
    };
    const p = run({
        today:'2026-12-25',
        accounts:[{id:'a', initial:1500000}],
        plan:{salary:15, bonus:28, loans:[loan]},
        transactions:[{id:'payment-loan10k-0', account:'a', kind:'expense', date:'2026-12-20', category:'贷款还款', cents:180000, include:true, stats:true, payment:'loan10k-0'}],
        rules:[]
    });
    const d = p.loans[0];
    assert.equal(d.done, 1);
    assert.equal(d.items[0].principal, 170000);
    assert.equal(d.items[0].interest, 10000);
    assert.equal(d.items[0].locked, true);
    assert.equal(d.remaining, 830000);
    assert.equal(d.paidInterest, 10000);
    assert.equal(d.items[1].interest, 4150);
    assert.equal(d.items[1].principal, 175850);
});
test("3.1.2-P3-2 全额提前结清8340（余本8300+息30+费10）余额4860、余本0、付息130、手续费单列且清除未来预留",()=>{
    const baseLoan = {
        id:'loan10k', name:'测试分期', principal:1000000, installment:180000, apr:1200,
        term:6, start:'2026-12-20', day:20, account:'a',
        lockedHistory:[{index:0, date:'2026-12-20', principal:170000, interest:10000, cents:180000, account:'a', estimated:true}],
        payoff:{date:'2026-12-25', account:'a', totalCents:834000, principalCents:830000, interestCents:3000, feeCents:1000, txId:'payoff-loan10k', linkedExisting:false, settledAt:100}
    };
    const p0Tx = {id:'payment-loan10k-0', account:'a', kind:'expense', date:'2026-12-20', category:'贷款还款', cents:180000, include:true, stats:true, payment:'loan10k-0'};
    const payoffTx = {id:'payoff-loan10k', account:'a', kind:'expense', date:'2026-12-25', category:'贷款还款', cents:834000, include:true, stats:true, payment:'loan10k-payoff'};

    const settled = run({
        today:'2026-12-25',
        accounts:[{id:'a', initial:1500000}],
        plan:{salary:15, bonus:28, loans:[baseLoan]},
        transactions:[p0Tx, payoffTx],
        rules:[]
    });
    assert.equal(settled.balance, 486000);
    assert.equal(settled.reserve, 0);
    assert.equal(settled.scheduled.length, 0);
    assert.equal(settled.loans[0].remaining, 0);
    assert.equal(settled.loans[0].settled, true);
    assert.equal(settled.loans[0].paidInterest, 13000);
    assert.equal(settled.loans[0].interest, 13000);
    assert.equal(settled.loans[0].payoffFee, 1000);

    // Future payoff must NOT settle early
    const futurePayoff = run({
        today:'2026-12-24',
        accounts:[{id:'a', initial:1500000}],
        plan:{salary:15, bonus:28, loans:[baseLoan]},
        transactions:[p0Tx, payoffTx],
        rules:[]
    });
    assert.equal(futurePayoff.loans[0].settled, false);
    assert.equal(futurePayoff.loans[0].remaining, 830000);

    // Excluded payoff tx restores active remaining principal
    const excludedPayoff = run({
        today:'2026-12-25',
        accounts:[{id:'a', initial:1500000}],
        plan:{salary:15, bonus:28, loans:[baseLoan]},
        transactions:[p0Tx, {...payoffTx, include:false}],
        rules:[]
    });
    assert.equal(excludedPayoff.loans[0].settled, false);
    assert.equal(excludedPayoff.loans[0].remaining, 830000);
});
test("3.1.2-P3-3 二次编辑保留首轮剩余本金校准（8000→6240，第二期改5%利息26.00）且balanceOnly不计有效还款",()=>{
    const loan = {
        id:'loan-cal', name:'校准二次编辑', principal:1000000, installment:180000, apr:500,
        term:6, start:'2026-11-20', day:20, account:'a',
        principalAdjustmentIndex:1,
        principalAdjustmentCents:800000,
        lockedHistory:[
            {index:0, date:'2026-11-20', principal:170000, interest:10000, cents:180000, account:'a', estimated:true},
            {index:1, date:'2026-12-20', principal:176000, interest:4000, cents:180000, account:'a', estimated:true}
        ]
    };
    const txs = [
        {id:'p0', account:'a', kind:'expense', date:'2026-11-20', category:'贷款还款', cents:180000, include:true, stats:true, payment:'loan-cal-0'},
        {id:'p1', account:'a', kind:'expense', date:'2026-12-20', category:'贷款还款', cents:180000, include:true, stats:true, payment:'loan-cal-1'}
    ];
    const p = run({today:'2026-12-25', accounts:[{id:'a', initial:1500000}], plan:{salary:15, bonus:28, loans:[loan]}, transactions:txs, rules:[]});
    const d = p.loans[0];
    assert.equal(d.done, 2);
    assert.equal(d.remaining, 624000);
    assert.equal(d.items[2].interest, 2600);
    assert.equal(d.items[2].principal, 177400);

    // balanceOnly / stats:false must NOT mark installment paid or settle payoff
    const pBalOnly = run({
        today:'2026-12-25',
        accounts:[{id:'a', initial:1500000}],
        plan:{salary:15, bonus:28, loans:[{...loan, payoff:{date:'2026-12-25', account:'a', totalCents:624000, principalCents:624000, interestCents:0, feeCents:0, txId:'po', linkedExisting:false, settledAt:1}}]},
        transactions:[
            txs[0],
            {...txs[1], balanceOnly:true, stats:false},
            {id:'po', account:'a', kind:'expense', date:'2026-12-25', category:'贷款还款', cents:624000, include:true, balanceOnly:true, stats:false, payment:'loan-cal-payoff'}
        ],
        rules:[]
    });
    assert.equal(pBalOnly.loans[0].done, 1);
    assert.equal(pBalOnly.loans[0].settled, false);

    // Non-contiguous paid periods (0 and 2 paid, 1 unpaid) must NOT drop Period 2 on early payoff
    const gapLoan = {
        id:'loan-gap', name:'跳期结清', principal:1000000, installment:180000, apr:1200,
        term:6, start:'2026-10-20', day:20, account:'a',
        lockedHistory:[
            {index:0, date:'2026-10-20', principal:170000, interest:10000, cents:180000, account:'a', estimated:true},
            {index:2, date:'2026-12-20', principal:173417, interest:6583, cents:180000, account:'a', estimated:true}
        ],
        payoff:{date:'2026-12-25', account:'a', totalCents:650000, principalCents:649000, interestCents:1000, feeCents:0, txId:'po-gap', linkedExisting:false, settledAt:1}
    };
    const pGap = run({
        today:'2026-12-25',
        accounts:[{id:'a', initial:1500000}],
        plan:{salary:15, bonus:28, loans:[gapLoan]},
        transactions:[
            {id:'g0', account:'a', kind:'expense', date:'2026-10-20', category:'贷款还款', cents:180000, include:true, stats:true, payment:'loan-gap-0'},
            {id:'g2', account:'a', kind:'expense', date:'2026-12-20', category:'贷款还款', cents:180000, include:true, stats:true, payment:'loan-gap-2'},
            {id:'po-gap', account:'a', kind:'expense', date:'2026-12-25', category:'贷款还款', cents:650000, include:true, stats:true, payment:'loan-gap-payoff'}
        ],
        rules:[]
    });
    assert.equal(pGap.loans[0].settled, true);
    assert.equal(pGap.loans[0].done, 2);
    assert.equal(pGap.loans[0].paidInterest, 17583);
});


test("3.2 单薪跨年与月末夹紧",()=>{
    let x=data(); x.plan.frequency="once"; x.plan.salary=31; x.today="2027-02-28";
    assert.deepEqual([run(x).start,run(x).nextDate],["2027-02-28","2027-03-31"]);
    x.today="2026-12-31"; assert.equal(run(x).nextDate,"2027-01-31");
});
test("3.2 多次到账采用最近发薪边界，夹紧日期去重",()=>{
    let x=data(); x.plan.extraDays=[18,29,30,31]; x.today="2027-02-19";
    assert.deepEqual([run(x).start,run(x).nextDate],["2027-02-18","2027-02-28"]);
    x.today="2027-02-28"; assert.equal(run(x).nextDate,"2027-03-15");
});
test("3.2 不固定收入按自然月计算，无虚假未到账提醒",()=>{
    let x=data(); x.plan.frequency="irregular";
    const p=run(x);assert.deepEqual([p.start,p.end],["2026-12-01","2026-12-31"]);
    assert(!p.alerts.some(s=>s.includes("匹配到")));
});
test("3.2 卡间划转不增加收入，专用储蓄卡自动排除，手动选择优先",()=>{
    let x=data();x.accounts[0].initial=0;x.accounts.push({id:"c",initial:0,savingsOnly:true});
    x.transactions=[tx({kind:"income",cents:1000000}),tx({kind:"transfer",to:"c",cents:200000})];
    assert.equal(run(x).available,620000);
    x.plan.accounts=["a","c"];assert.equal(run(x).available,820000);
});
test("3.2 合计够用时仍识别单张卡缺口，转入后解除",()=>{
    let x=data();x.accounts.push({id:"c",initial:300000});x.accounts[0].initial=100000;
    assert.equal(run(x).available,220000);assert.equal(run(x).cardRisks[0].shortfall,80000);
    x.transactions=[tx({kind:"transfer",account:"c",to:"a",cents:80000})];
    assert.deepEqual(run(x).cardRisks,[]);
});
test("3.2 以整笔收入为分母并吸收尾差",()=>{
    let p=JSON.parse(allocationProposal(JSON.stringify({amount:1000001,rules:[{value:500000},{percent:true,value:3000},{takesRemaining:true}]})));
    assert.deepEqual(p,{amounts:[500000,300000,200001],remaining:0});
});
