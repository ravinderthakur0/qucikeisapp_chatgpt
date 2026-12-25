function valueOf(field) {
  if ('stringValue' in field) return field.stringValue;
  if ('integerValue' in field) return Number(field.integerValue);
  if ('doubleValue' in field) return field.doubleValue;
  if ('booleanValue' in field) return field.booleanValue;
  if ('timestampValue' in field) return field.timestampValue;
  if ('arrayValue' in field) return (field.arrayValue.values || []).map(valueOf);
  if ('mapValue' in field) return decode(field.mapValue.fields);
  return null;
}
function decode(fields = {}) {
  return Object.fromEntries(Object.entries(fields).map(([key, field]) => [key, valueOf(field)]));
}

function fieldOf(value) {
  if (value instanceof Date) return {timestampValue: value.toISOString()};
  if (typeof value === 'string') return {stringValue: value};
  if (typeof value === 'boolean') return {booleanValue: value};
  if (Number.isSafeInteger(value)) return {integerValue: String(value)};
  if (Array.isArray(value)) return {arrayValue: {values: value.map(fieldOf)}};
  if (value === null) return {nullValue: null};
  return {mapValue: {fields: encode(value)}};
}
function encode(data) {
  return Object.fromEntries(Object.entries(data).map(([key, value]) => [key, fieldOf(value)]));
}

export function firestore(database, token, request = (url, options) => fetch(url, options)) {
  const name = 'projects/quickiesnewsapp/databases/' + database + '/documents';
  const root = 'https://firestore.googleapis.com/v1/' + name;
  const call = (path, init) => request(root + path, {
    ...init,
    headers: {Authorization: 'Bearer ' + token, 'Content-Type': 'application/json'},
    signal: AbortSignal.timeout(7000),
  });
  const load = async (ref, fields) => {
    const query = fields ? '?' + new URLSearchParams(fields.map(key => ['mask.fieldPaths', key])) : '';
    const response = await call('/' + ref + query);
    if (response.status === 404) return {exists: false, data: () => undefined};
    if (!response.ok) throw new Error('Firestore read failed');
    const doc = await response.json();
    return {exists: true, data: () => decode(doc.fields), updateTime: doc.updateTime};
  };
  const write = (ref, data, previous) => ({
    update: {name: name + '/' + ref, fields: encode(data)},
    currentDocument: previous.exists ? {updateTime: previous.updateTime} : {exists: false},
  });
  const commit = writes => call(':commit', {method: 'POST', body: JSON.stringify({writes})});

  return {
    doc: ref => ref,
    read: load,
    async save(ref, data, previous) {
      const response = await commit([write(ref, data, previous)]);
      if (!response.ok && ![400, 409, 412].includes(response.status)) {
        throw new Error('Firestore write failed');
      }
      if (!response.ok) throw new Error('Firestore document changed');
    },
    async runTransaction(operation) {
      for (let attempt = 0; attempt < 3; attempt++) {
        const reads = new Map();
        const writes = [];
        const result = await operation({
          async get(ref) {
            if (!reads.has(ref)) reads.set(ref, await load(ref));
            return reads.get(ref);
          },
          set(ref, data) {
            if (!reads.has(ref)) throw new Error('Missing write precondition');
            writes.push(write(ref, data, reads.get(ref)));
          },
        });
        if (!writes.length) return result;
        const response = await commit(writes);
        if (response.ok) return result;
        const problem = await response.json().catch(() => ({}));
        if (!['ABORTED', 'ALREADY_EXISTS', 'FAILED_PRECONDITION'].includes(problem.error?.status)) {
          throw new Error('Firestore aggregation failed');
        }
      }
      throw new Error('Firestore contention');
    },
  };
}
