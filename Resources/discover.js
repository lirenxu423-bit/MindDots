// The host supplies local term features only. No filesystem or model access.
function discover({rows,hidden,pins,interest}) {
 const denied=new Set(hidden.map(k=>k.split(":")[1])), fixed=new Set(pins)
 const groups=new Map()
 for (const [i,r] of rows.entries()) {
   for (const [key,weight] of Object.entries(r.terms)) {
     if(denied.has(key.split(":")[1])&&!fixed.has(key))continue
     if(!groups.has(key))groups.set(key,[])
     groups.get(key).push(i)
   }
 }
 const ranked=[]
 for (const [key,refs] of groups) {
   const seen=new Set(), titles=new Set()
   let activity=0, proof=0, human=0, ai=0, title=0
   for(const i of refs.slice().sort((a,b)=>rows[b].terms[key]-rows[a].terms[key]||rows[b].activity-rows[a].activity)){
     const r=rows[i], w=r.terms[key]
     if(seen.has(r.hash)||titles.has(r.title))continue
     seen.add(r.hash); titles.add(r.title)
     activity+=r.activity
     if(w>=3)proof++
     if(w===6)human++
     if(w===5)ai++
     if(w===3)title++
   }
   const n=seen.size
   if(!fixed.has(key) && (n<2 || !proof || (n===2 && proof===1 && !human && !ai)))continue
   const phrase=key.split(':')[1]
   const specificity=phrase.length>=4 && phrase.length<=10 ? 2 : 0
   const score=2*Math.log2(n+1)+Math.min(6,activity)+Math.min(6,human*3+ai*2)+
     Math.min(4,title)+specificity+(interest[key]??0)-Math.max(0,n/Math.max(1,rows.length)-0.12)*24
   ranked.push({key,refs,n,score,activity,human,ai,title})
 }
 ranked.sort((a,b)=>b.score-a.score||a.key.localeCompare(b.key,'zh'))
 const result=[], used=[],names=new Set(pins.map(k=>k.split(':')[1]))
 for (const t of ranked) {
   if(fixed.has(t.key)){result.push(t);continue}
   const label=t.key.split(':')[1]
   if(names.has(label)||used.length>=20)continue
   const ids=new Set(t.refs.map(i=>rows[i].hash))
   if(used.some(s=>s.intersection(ids).size>=0.8*Math.max(s.size,ids.size)))continue
   used.push(ids);names.add(label);result.push(t)
 }
 return result
}

function rankTopics(input) {
    return JSON.stringify({engine: "mindmyfiles-local", topics: discover(JSON.parse(input))})
}
