// Host-independent preflight over a reviewed export. No network/database writes.
export function checkRelationships({branches,students,classes,guardians,links,routes,academicYears}) {
 const issues=[],key=x=>`${x.tenantId}/${x.branchId}`,seen=new Set();
 for(const link of links){const scope=key(link),identity=`${scope}/${link.studentId}/${link.academicYearId}`;
  if(seen.has(identity))issues.push({identity,code:'duplicate_assignment'});seen.add(identity);
  const student=students.find(s=>s.studentId===link.studentId&&key(s)===scope),route=routes.find(r=>r.routeId===link.routeId&&key(r)===scope);
  if(!branches.some(b=>key(b)===scope))issues.push({identity,code:'unknown_branch'});
  if(!student)issues.push({identity,code:'student_outside_branch'});
  if(student&&!classes.some(c=>c.classId===student.classId&&key(c)===scope))issues.push({identity,code:'orphan_class'});
  if(!academicYears.some(y=>y.academicYearId===link.academicYearId&&key(y)===scope))issues.push({identity,code:'year_outside_branch'});
  if(!route||![link.pickupStopId,link.dropStopId].every(id=>route.stopIds.includes(id)))issues.push({identity,code:'route_stop_mismatch'});
  if(link.status==='active'&&!guardians.some(g=>g.studentId===link.studentId&&key(g)===scope&&g.uid))issues.push({identity,code:'missing_guardian'});
 }
 return issues;
}
