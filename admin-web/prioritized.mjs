export const countries = {Canada:'CA',USA:'US',India:'IN','United Kingdom':'GB',Australia:'AU','New Zealand':'NZ'};
export const priorityAreas=[["GB-ENGLAND","England"],["GB-NORTHERNIRELAND","Northern Ireland"],["GB-SCOTLAND","Scotland"],["GB-WALES","Wales"],["AU-AUSTRALIANCAPITALTERRITORY","Australian Capital Territory"],["AU-NEWSOUTHWALES","New South Wales"],["AU-NORTHERNTERRITORY","Northern Territory"],["AU-QUEENSLAND","Queensland"],["AU-SOUTHAUSTRALIA","South Australia"],["AU-TASMANIA","Tasmania"],["AU-VICTORIA","Victoria"],["AU-WESTERNAUSTRALIA","Western Australia"],["NZ-AUCKLAND","Auckland"],["NZ-BAYOFPLENTY","Bay of Plenty"],["NZ-CANTERBURY","Canterbury"],["NZ-GISBORNE","Gisborne"],["NZ-HAWKESBAY","Hawke's Bay"],["NZ-MANAWATWHANGANUI","Manawatū-Whanganui"],["NZ-MARLBOROUGH","Marlborough"],["NZ-NELSON","Nelson"],["NZ-NORTHLAND","Northland"],["NZ-OTAGO","Otago"],["NZ-SOUTHLAND","Southland"],["NZ-TARANAKI","Taranaki"],["NZ-TASMAN","Tasman"],["NZ-WAIKATO","Waikato"],["NZ-WELLINGTON","Wellington"],["NZ-WESTCOAST","West Coast"]];
export const interests = 'Trending Local National World Politics Business Sports Tech Entertainment Lifestyle Health Science Environment Education Immigration Crime'.split(' ');

export function readPriorityWorkbook(xlsx, book) {
  const groups = Object.fromEntries(Object.values(countries).map(code => [code, []]));
  const urls = new Set();
  for (const sheet of [...Object.keys(countries), 'Defected RSS']) {
    const low = sheet === 'Defected RSS';
    const [header,...rows] = xlsx.utils.sheet_to_json(book.Sheets[sheet], {header:1, defval:'',blankrows:false});
    if (header?.join('|') !== 'Category|City|Province|Country|Outlet|RSS Feed URL|Class') throw Error('Check columns in ' + sheet);
    for (const [index,raw] of rows.entries()) {
      const [category,city,province,name,publisher,url,grade] = raw.map(value=>String(value).trim());
      const country = countries[name];
      const target = new URL(url);
      if(province && ['GB','AU','NZ'].includes(country) && !priorityAreas.some(([code,label])=>code.startsWith(country+'-') && province===label)) throw Error('Unknown region '+province+' in '+sheet);
      if (!Object.hasOwn(countries,name) || (!low && name !== sheet) ||
          !interests.includes(category) || !publisher || !/^[ABC]$/.test(grade) ||
          (category === 'Local' ? !province : province || city) ||
          !['https:', 'http:'].includes(target.protocol) || target.username || target.password ||
          !target.hostname.includes('.') || urls.has(url)) throw Error('Invalid or duplicate feed in '+sheet+' row '+(index+2));
      urls.add(url);
      groups[country].push({category,city,province,country,publisher,url,grade,low});
    }
  }
  return groups;
}

export function mergePriority(previous, incoming) {
  const rows = new Map(previous.map(row=>[row.url,row]));
  for(const row of incoming) rows.set(row.url,{...rows.get(row.url),...row});
  return [...rows.values()];
}

export function exportPriority(xlsx,groups) {
  const book=xlsx.utils.book_new();
  const byCode=Object.fromEntries(Object.entries(countries).map(([name,code])=>[code,name]));
  const rows=Object.values(groups).flat();
  for(const name of [...Object.keys(countries),'Defected RSS']){
    const sheet=[['Category','City','Province','Country','Outlet','RSS Feed URL','Class']];
    for(const r of rows){
      if((r.low?'Defected RSS':byCode[r.country])===name) sheet.push([r.category,r.city,r.province,byCode[r.country],r.publisher,r.url,r.grade]);
    }
    xlsx.utils.book_append_sheet(book,xlsx.utils.aoa_to_sheet(sheet),name);
  }
  return book;
}

// The workbook identifies coverage and processing order, never usage rights.
export function stagePriority(previous,groups) {
  const prior=new Map(Object.values(previous).flat().map(r=>[r.url,r]));
  const assigned=new Map(Object.values(groups).flat().map(r=>[r.url,r.country]));
  return Object.fromEntries(Object.entries(groups).map(([country,rows])=>{
    const kept=(previous[country]??[]).filter(r=>!assigned.has(r.url)||assigned.get(r.url)===country);
    const changes=rows.map(row=>{
      const old=prior.get(row.url);
      if(old && old.country===country && old.publisher===row.publisher) return {...old,...row};
      return {...row,enabled:false,usagePermission:'unverified'};
    });
    return [country,mergePriority(kept,changes)];
  }));
}

export function updatePrioritySource(rows, expected, enabled) {
  const index = rows.findIndex(row => row.url === expected.url);
  const row = rows[index];
  const reviewed = ['publisher', 'country', 'province', 'city', 'category',
    'enabled', 'usagePermission', 'healthStatus', 'validation'];
  if (!row || reviewed.some(key => row[key] !== expected[key])) {
    throw new Error('This feed changed. Refresh the list and review it again.');
  }
  if (enabled && (
    ['restricted', 'denied'].includes(row.usagePermission) ||
    ['restricted', 'retired'].includes(row.healthStatus)
  )) {
    throw new Error('This feed has a restriction that needs to be resolved before it can be enabled.');
  }
  const updated = {...row, enabled};
  // The owner activates the source. This records approval, not a successful RSS test.
  if (enabled) updated.usagePermission = 'approved';
  return rows.map((entry, position) => position === index ? updated : entry);
}

export function feedLocationKey(value) {
  return typeof value === 'string' ? value.normalize('NFKC').trim().replace(/\s+/g, ' ').toLowerCase() : '';
}

export function feedLocationOptions(rows, field) {
  const locations = new Map();
  for (const row of rows) {
    const key = feedLocationKey(row[field]);
    if (key && !locations.has(key)) locations.set(key, row[field].trim());
  }
  return [...locations].sort((left, right) => left[1].localeCompare(right[1]));
}
