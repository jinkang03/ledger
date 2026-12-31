// Offline planning engine. The shipped file runs in JavaScriptCore and in Node tests.
// All monetary input/output here is integer cents. Dates are Gregorian local YYYY-MM-DD.
"use strict";
function calculateLedger(input) {
    const x = typeof input === "string" ? JSON.parse(input) : input;
    const p = x.plan || {}, now = x.today, month = now.slice(0,7);
    const iso = d => new Date(d).toISOString().slice(0,10);
    const day = d => Date.parse(d+"T00:00:00Z") / 86400000;
    const move = (d,n) => iso((day(d)+n)*86400000);
    function due(m, n, delta=0) {
        let y=Number(m.slice(0,4)), k=Number(m.slice(5,7))-1+delta;
        const last=new Date(Date.UTC(y,k+1,0)).getUTCDate();
        return iso(Date.UTC(y,k,Math.min(last,Math.max(n,1))));
    }
    const sum = (list,get) => list.reduce((v,it)=>v+get(it),0);
    // A short month can clamp two paydays to the same day. Count that boundary once.
    const irregular = p.frequency === "irregular";
    const paydays = new Map();
    for(let i=-2;i<=2;i++){
        if(irregular) {
            paydays.set(due(month,1,i),"月初");
        } else {
            paydays.set(due(month,p.salary,i),"工资");
            if(p.frequency !== "once") {
                paydays.set(due(month,p.bonus,i),"绩效");
                for(const d of (p.extraDays||[])) {
                    const date = due(month,d,i);
                    if(!paydays.has(date)) paydays.set(date,"其他发薪");
                }
            }
        }
    }
    const milestones = [...paydays].map(([date,title])=>({date,title})).sort((a,b)=>a.date.localeCompare(b.date));
    const prev=milestones.filter(v=>v.date<=now).pop(), next=milestones.find(v=>v.date>now);
    const firstPhase = prev.title==="工资" || irregular;
    const days=day(next.date)-day(now);

    const planAccounts = Array.isArray(p.accounts) ? p.accounts : [];
    const useCustomAccounts = Boolean(p.useCustomAccounts);
    const needsAccountReselect = useCustomAccounts && planAccounts.length === 0;
    const funds = new Set(
        needsAccountReselect
            ? []
            : (planAccounts.length ? planAccounts : x.accounts.filter(v=>!v.credit&&!v.archived&&!v.savingsOnly).map(v=>v.id))
    );

    // Unified cutoff: exclude future-dated rows, non-included memos, and unconfirmed planned entries.
    const allTxs = Array.isArray(x.transactions) ? x.transactions : [];
    const txById = Object.create(null);
    for (const t of allTxs) {
        if (t && t.id) txById[t.id] = t;
    }
    const isActiveTx = t => Boolean(t && t.date <= now && t.include && !t.planned);
    const isActiveLoanPayment = t => Boolean(isActiveTx(t) && t.kind === "expense" && !t.balanceOnly && t.stats !== false);
    const fixedPeriodOf = t => {
        if (t.fixed && t.id) {
            const pref = "recurring-" + t.fixed + "-";
            if (t.id.startsWith(pref)) {
                const tail = t.id.slice(pref.length);
                const m = /^([1-9]\d{3}-(0[1-9]|1[0-2]))(?:-|$)/.exec(tail);
                if (m) return m[1];
            }
        }
        return (t.date || "").slice(0, 7);
    };
    const isFixedOrLoanOffset = t => {
        if (!t || !t.offset) return false;
        if (t.origFixed === true) return true;
        if (t.origFixed === false) return false;
        if (t.refundFor && txById[t.refundFor]) {
            const orig = txById[t.refundFor];
            return Boolean(orig.fixed || orig.payment);
        }
        const candidates = allTxs.filter(e =>
            e && e.kind === "expense" && e.category === t.offset &&
            (!t.origDate || e.date === t.origDate)
        );
        return candidates.length > 0 && candidates.every(e => Boolean(e.fixed || e.payment));
    };

    const txs = allTxs.filter(isActiveTx);
    let balance=sum(x.accounts.filter(a=>funds.has(a.id)),a=>a.initial);
    let rawSpent=0, capSpent=0, priorPhaseRefundCredit=0;
    let monthFixedSpent=0, monthVariableSpent=0;
    const history={}, vehicle={}, costs=Object.create(null), daysByDate={}, scheduled=[];
    const key=(id,k)=>id+"-"+k;
    const priorMonth = due(month,1,-1).slice(0,7);
    const paid = new Set(txs.filter(isActiveLoanPayment).map(t=>t.payment).filter(Boolean));

    // Payday income verification: balanceOnly (!stats) must never clear unverified salary/bonus alerts.
    const boundRuleId = prev.title==="工资" ? (p.salaryRuleId||"") : (p.bonusRuleId||"");
    const boundTxSet = new Set(Array.isArray(p.salaryTxIds) ? p.salaryTxIds : []);
    const matchByCat = p.matchPaydayByCategory !== false;
    const incomeSeen=irregular || txs.some(t=>{
        if(t.kind!=="income" || t.stats===false || t.offset || t.date<prev.date) return false;
        if(t.id && boundTxSet.has(t.id)) return true;
        if(prev.title==="其他发薪") return true;
        if(boundRuleId && t.fixed===boundRuleId) return true;
        if(matchByCat && t.category===prev.title) return true;
        return false;
    });

    const customVehicle = new Set(Array.isArray(p.vehicle) ? p.vehicle.filter(Boolean) : []);
    const vehicleRegex = /汽车|车贷|加油|油费|车险|车保|停车|过路|高速|洗车|车位|充电桩|汽车维修|汽车保养|车辆维修|车辆保养|修车|车检|年检/;
    const isVehicleCat = c => customVehicle.has(c) || vehicleRegex.test(c);

    const cardBalances = new Map(x.accounts.map(a=>[a.id,a.initial]));
    const required = new Map();
    for(const t of txs) {
        cardBalances.set(t.account,(cardBalances.get(t.account)||0)+(t.kind==="income"?t.cents:-t.cents));
        if(t.kind==="transfer") cardBalances.set(t.to,(cardBalances.get(t.to)||0)+t.cents);
        if(funds.has(t.account)) balance+=t.kind==="income"?t.cents:-t.cents;
        if(t.kind==="transfer"&&funds.has(t.to))balance+=t.cents;
        if(!t.stats || t.kind==="transfer")continue;
        const c=t.offset||t.category, amt=t.offset?-t.cents:t.kind==="expense"?t.cents:0;
        const ym=t.date.slice(0,7);
        const isFixedOffset = isFixedOrLoanOffset(t);
        const isFixedOrLoan = Boolean(t.payment || t.fixed || isFixedOffset);
        if(amt && t.date>=prev.date && funds.has(t.account) && !isFixedOrLoan) {
            rawSpent+=amt;
            if(t.offset && t.origDate && t.origDate<prev.date) {
                priorPhaseRefundCredit+=t.cents;
            } else {
                capSpent+=amt;
            }
        }
        if(amt){
            history[ym]=(history[ym]||0)+amt;
            if(ym===month) {
                costs[c]=(costs[c]||0)+amt;
                if(isFixedOrLoan) monthFixedSpent+=amt;
                else monthVariableSpent+=amt;
                if(isVehicleCat(c)) vehicle[c]=(vehicle[c]||0)+amt;
            }
        }
        const v=daysByDate[t.date]||(daysByDate[t.date]={income:0,expense:0});
        if(t.kind==="income"&&!t.offset)v.income+=t.cents;
        else v.expense+=amt;
    }

    // If refund did not carry origDate, any net-negative capSpent is treated as prior-phase refund credit under hard-cap mode.
    if(capSpent<0) {
        priorPhaseRefundCredit+=-capSpent;
        capSpent=0;
    }
    const refundRestoresCap = Boolean(p.refundRestoresPhaseCap);
    const spent = refundRestoresCap ? rawSpent : capSpent;

    let reserve=p.reserve||0;
    let sameDayReserve=0;
    let upcomingMonthFixed=0;
    const reserveSameDay = Boolean(p.reserveSameDayPaydayBills);

    const addBill=(id,title,date,cents,account,kind,opts={})=>{
        const toAcc = opts.to || "";
        const isInternalTransfer = kind==="transfer" && funds.has(account) && funds.has(toAcc);
        const affectsFunds = funds.has(account) && kind!=="income" && !isInternalTransfer;
        const billMonth = opts.month || date.slice(0,7);
        const overdue = Boolean(opts.overdue);
        let deductsReserve = false;
        if (kind!=="income" && date<=next.date && !(kind==="transfer" && toAcc===account)) {
            required.set(account,(required.get(account)||0)+cents);
        }
        if(affectsFunds) {
            if(date<next.date) {
                reserve+=cents;
                deductsReserve=true;
            } else if(date===next.date) {
                sameDayReserve+=cents;
                if(reserveSameDay) {
                    reserve+=cents;
                    deductsReserve=true;
                }
            }
        }
        // Scope of this report is the whole ledger. Transfers change liquidity only.
        if(billMonth===month && (kind==="expense" || kind==="loan")) {
            upcomingMonthFixed+=cents;
        }
        if(overdue || day(date)-day(now)<=62) {
            if(scheduled.length>=50000) throw new Error("待办数量过多，请检查账单起始月份与规则");
            scheduled.push({
                id, title, date, cents, kind, account,
                ruleId: opts.ruleId || "",
                month: billMonth,
                overdue,
                deductsReserve
            });
        }
    };

    for(const r of x.rules) {
        if(!r.enabled)continue;
        const states = (r.states && typeof r.states === "object") ? r.states : null;
        const getPeriodState = ym => {
            if(states && Object.prototype.hasOwnProperty.call(states, ym)) return states[ym];
            if(r.handled === ym) return "confirmed";
            return "";
        };
        const txIdsMap = (r.txIds && typeof r.txIds === "object") ? r.txIds : null;
        const isDone = ym => {
            const st = getPeriodState(ym);
            if (st === "skipped") return true;
            const linkedById = txIdsMap && txIdsMap[ym] && txById[txIdsMap[ym]] ? [txById[txIdsMap[ym]]] : [];
            const linkedByRule = allTxs.filter(t => t && t.fixed === r.id && fixedPeriodOf(t) === ym);
            const linked = linkedById.length ? linkedById : linkedByRule;
            const hasActiveSettlement = linked.some(t => isActiveTx(t) && t.kind === r.kind);
            if (hasActiveSettlement) return true;
            if (st === "confirmed") {
                return linked.length === 0;
            }
            return false;
        };
        // Cross-month/cross-year carry: keep priorMonth unhandled bill if cycle spans priorMonth,
        // or rule startMonth/state/prior handling explicitly proves priorMonth was active.
        // Never backfill ancient historical months for legacy rules without startMonth.
        const includePriorMonth = !isDone(priorMonth) && (
            (r.startMonth && r.startMonth <= priorMonth) ||
            getPeriodState(priorMonth) === "pending" ||
            getPeriodState(priorMonth) === "overdue" ||
            (r.handled && r.handled < priorMonth) ||
            prev.date.slice(0,7) === priorMonth
        );
        // Long-running rules with a known creation month carry each unpaid period.
        // With legacy data, only explicit pending periods plus the existing one-month
        // policy apply. Never infer an earlier start from the last handled month.
        const offsetOf = value => {
            if(!/^[1-9]\d{3}-(0[1-9]|1[0-2])$/.test(value||"")) return null;
            return (Number(value.slice(0,4))-Number(month.slice(0,4)))*12+
                   Number(value.slice(5,7))-Number(month.slice(5,7));
        };
        const start = offsetOf(r.startMonth);
        const offsets = new Set();
        if(start===null && states) {
            for(const ym of Object.keys(states)) {
                const i=offsetOf(ym);
                if(i!==null && i<0 && ["pending","overdue"].includes(states[ym])) offsets.add(i);
            }
        }
        const first=start===null ? (includePriorMonth ? -1 : 0) : start;
        for(let i=first;i<=3;i++) offsets.add(i);
        for(const i of offsets) {
            const d=due(month,r.day,i);
            const ym=d.slice(0,7);
            if(start!==null && i<start) continue;
            if(isDone(ym)) continue;
            const overdue = d < now;
            addBill(r.id+"-"+d, r.title, d, r.cents, r.account, r.kind, {
                to: r.to || "",
                ruleId: r.id,
                month: ym,
                overdue
            });
        }
    }

    const loans=(p.loans||[]).map(l=>{
        const lockedMap = Object.create(null);
        if (Array.isArray(l.lockedHistory)) {
            for (const h of l.lockedHistory) {
                if (h && Number.isInteger(h.index) && h.index >= 0) lockedMap[h.index] = h;
            }
        }
        const payoffKey = l.id + "-payoff";
        const payoffTx = l.payoff && l.payoff.txId ? txById[l.payoff.txId] : null;
        const activePayoffTx = (payoffTx && isActiveLoanPayment(payoffTx))
            ? payoffTx
            : txs.find(t => t.payment === payoffKey && isActiveLoanPayment(t));
        const payoffActive = Boolean(l.payoff && l.payoff.date && l.payoff.date <= now && activePayoffTx);

        let remaining=l.principal, interest=0, paidInterest=0, pending=0, done=0, items=[];
        let settled=false, payoffFee=0;
        let lastPayoffIdx = -1;
        if (payoffActive) {
            for (let k = 0; k < l.term; k++) {
                if (paid.has(key(l.id, k)) || lockedMap[k]) lastPayoffIdx = k;
            }
        }

        for(let i=0;i<l.term && (remaining>0 || lockedMap[i]);i++){
            const id=key(l.id,i);
            const isPaid = paid.has(id);
            const lock = lockedMap[i];
            if (payoffActive && i > lastPayoffIdx) {
                break;
            }
            if (l.principalAdjustmentIndex === i && typeof l.principalAdjustmentCents === "number") {
                remaining = Math.max(0, l.principalAdjustmentCents);
            }
            if (payoffActive && !isPaid && !lock) {
                const gapFee = Math.round(remaining*l.apr/120000);
                const gapPrincipal = i===l.term-1?remaining:Math.min(remaining,Math.max(0,l.installment-gapFee));
                remaining = Math.max(0, remaining - gapPrincipal);
                continue;
            }
            let date, fee, principal, amount, locked=false, estimated=false;
            if (lock) {
                date = lock.date || due(l.start,l.day,i);
                principal = Math.max(0, lock.principal || 0);
                fee = Math.max(0, lock.interest || 0);
                amount = typeof lock.cents === "number" ? lock.cents : (principal + fee);
                locked = true;
                estimated = Boolean(lock.estimated);
            } else {
                date = due(l.start,l.day,i);
                fee = Math.round(remaining*l.apr/120000);
                principal = i===l.term-1?remaining:Math.min(remaining,Math.max(0,l.installment-fee));
                amount = principal+fee;
            }
            const item={id,date,principal,interest:fee,cents:amount,paid:isPaid,locked,estimated};
            items.push(item);
            remaining = Math.max(0, remaining - principal);
            interest += fee;
            if (item.paid){done++;paidInterest+=fee;}
            else if (!payoffActive) {
                pending+=principal;
                addBill(id,l.name,date,amount,l.account,"loan",{month:date.slice(0,7),overdue:date<now});
            }
        }
        if (payoffActive) {
            settled = true;
            pending = 0;
            const extraInterest = Math.max(0, l.payoff.interestCents || 0);
            payoffFee = l.payoff.feeCents || 0;
            paidInterest += extraInterest;
            interest = paidInterest;
        } else if (pending === 0 && items.length > 0 && items.every(it => it.paid)) {
            settled = true;
        }
        return {id:l.id,remaining:pending,interest,paidInterest,done,items,settled,payoffFee};
    });

    const left=balance-reserve;
    const cardRisks = x.accounts.filter(a=>!a.credit && required.has(a.id)).map(a=>{
        const need = required.get(a.id), balance = cardBalances.get(a.id);
        return {id:a.id,need,balance,shortfall:need-balance};
    }).filter(a=>a.shortfall>0);
    const cap=firstPhase?(p.firstLimit||0):(p.secondLimit||0);
    const available=cap>0?Math.min(left,cap-spent):left;

    // Separate fixed/loan bills from variable daily spending so month-start rent never extrapolates x31.
    const elapsed=Number(now.slice(8)), monthDays=Number(due(month,31).slice(8));
    const variableProjection = elapsed >= 3
        ? Math.round(Math.max(0, monthVariableSpent) * monthDays / elapsed)
        : Math.max(0, monthVariableSpent);
    const projection = Math.max(0, monthFixedSpent + variableProjection);

    // Divide historical average only by active recorded sample months (not empty months with no records).
    const sampleMonths = [1,2,3]
        .map(i=>due(month,1,-i).slice(0,7))
        .filter(k=>Object.prototype.hasOwnProperty.call(history, k));
    const averageMonths = sampleMonths.length;
    const average = averageMonths > 0
        ? Math.round(sum(sampleMonths, k=>Math.max(0, history[k]||0)) / averageMonths)
        : 0;

    const alerts=[];
    if(needsAccountReselect) alerts.push("参与计算的账户均已归档或移除，请重新选择参与计算的账户");
    if(average>0 && projection>average*1.25) {
        const label = averageMonths >= 3 ? "前三个月" : ("近 " + averageMonths + " 个月");
        alerts.push("按目前速度，预计支出将比" + label + "平均值高出 25% 以上");
    }
    if(available<0) alerts.push("预留资金或阶段预算不足，请核对待扣清单");
    if(!incomeSeen) alerts.push("本阶段尚未匹配到"+prev.title+"收入，未将预计收入计入余额");
    if(x.budget>0 && projection>x.budget) alerts.push("本月预计超出总预算");

    const top=Object.entries(costs).filter(v=>v[1]>0).sort((a,b)=>b[1]-a[1]).slice(0,5).map(v=>({name:v[0],cents:v[1]}));
    const goals=(p.pockets||[]).map(g=>{
        const value=(g.entries||[]).filter(e=>!e.date||e.date<=now).reduce((s,e)=>s+e.cents,0);
        const gap=Math.max(0,g.target-value);
        const periods=g.monthly>0?Math.ceil(gap/g.monthly):0;
        return {id:g.id,value,gap,periods,end:gap===0?now:periods>0&&periods<10000?due(month,p.salary,periods):""};
    });
    scheduled.sort((a,b)=>a.date.localeCompare(b.date));
    return JSON.stringify({
        start:prev.date, end:move(next.date,-1), next:next.title, nextDate:next.date,
        cardRisks, firstPhase, days, balance, spent, reserve, sameDayReserve, priorPhaseRefundCredit,
        needsAccountReselect, available,
        daily:Math.floor(Math.max(0,available)/days),
        projection, fixedSpent:monthFixedSpent, variableSpent:monthVariableSpent, upcomingMonthFixed,
        average, averageMonths, previous:history[priorMonth]||0,
        vehicle, alerts, daysByDate, loans, goals, scheduled, top
    });
}
function allocationProposal(input){
    const x=JSON.parse(input);
    let remaining=x.amount;
    const amounts=x.rules.map(r=>{
        let request=r.takesRemaining?remaining:r.percent?Math.round(x.amount*r.value/10000):r.value;
        const value=Math.min(remaining,Math.max(0,request));
        remaining-=value;
        return value;
    });
    return JSON.stringify({amounts,remaining});
}
if(typeof module!=="undefined") module.exports={calculateLedger,allocationProposal};
