import {stagePriority,readPriorityWorkbook,exportPriority,priorityAreas,countries,mergePriority} from "../admin-web/prioritized.mjs";
import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { readFileSync } from "node:fs";
import test from "node:test";
import {regions} from '../admin-web/validation.mjs';
import {usRegions} from '../admin-web/regions-us.mjs';
import {indiaRegions} from '../admin-web/regions-in.mjs';
const feedAreas=Object.entries({...regions,...usRegions,...indiaRegions});

const xlsx = createRequire(import.meta.url)("../admin-web/vendor/xlsx-0.20.3.mini.min.js");
const workbookBytes = workbook => xlsx.write(workbook, { type: "array", bookType: "xlsx", compression: true });

test("All reader subdivisions map to matching admin coverage areas", () => {
  const rows = JSON.parse(readFileSync(new URL("../flutter_app/assets/news/regions.json", import.meta.url)));
  const actual = new Map([...feedAreas,...priorityAreas]);
  for (const [code, label, country] of rows) {
    if (code !== country) assert.equal(actual.get(code), label);
  }
});
test('rejects duplicate URLs and preserves disabled rows on reimport',()=>{
  const groups = Object.fromEntries(Object.values(countries).map(c=>[c,[]]));
  const item={country:'CA',category:'World',publisher:'Test',province:'',city:'',url:'https://example.org/rss',low:false,grade:'B'};
  groups.CA=[item,item];
  assert.throws(()=>readPriorityWorkbook(xlsx,exportPriority(xlsx,groups)),/duplicate/);
  groups.CA=[item];
  const before={CA:[{...item,enabled:false,usagePermission:'restricted'}]};
  assert.deepEqual(stagePriority(before,groups).CA,before.CA);
});
test('six-country priority workbook retains every primary and low-priority URL after reimport',()=>{
 const groups=Object.fromEntries(Object.values(countries).map(c=>[c,JSON.parse(readFileSync(new URL('../flutter_app/assets/news/rss-'+c+'.json',import.meta.url)))]));
 const book=xlsx.read(workbookBytes(exportPriority(xlsx,groups)),{type:'array'});
 const parsed=readPriorityWorkbook(xlsx,book);
 for(const c of Object.keys(groups)){
    assert.ok(groups[c].every(r=>r.enabled===true && r.usagePermission==='approved'));
    assert.deepEqual(parsed[c],groups[c].map(({enabled,usagePermission,...r})=>r));
  }
  assert.deepEqual(stagePriority(groups,parsed),groups);
 const staged=stagePriority({},parsed);
 assert.ok(Object.values(staged).flat().every(r=>r.enabled===false && r.usagePermission==='unverified'));
 staged.CA[0].enabled=true;
 staged.CA[0].usagePermission='approved';
 assert.deepEqual(stagePriority(staged,parsed),staged);
 const all=Object.values(parsed).flat();
 assert.equal(all.filter(r=>r.low).length,467);
 assert.equal(all.filter(r=>!r.low).length,774);
 assert.deepEqual(mergePriority(all,all),all);
 assert.equal(mergePriority([{...all[0],enabled:false}],all)[0].enabled,false);
});
