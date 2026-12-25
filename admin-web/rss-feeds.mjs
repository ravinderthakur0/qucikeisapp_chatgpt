import {feedRegions, countryForRegion} from './feed-workbook.mjs';
import {countries, priorityAreas, interests, feedLocationKey, feedLocationOptions, updatePrioritySource} from './prioritized.mjs';
import {publicHttps} from './validation.mjs';

function element(tag, text, className) {
  const node = document.createElement(tag);
  if (text !== undefined) node.textContent = text;
  if (className) node.className = className;
  return node;
}

function selectField(name, entries, value) {
  const label = element('label', name);
  const select = element('select');
  select.setAttribute('aria-label', name);
  setOptions(select, entries, value);
  label.append(select);
  return [label, select];
}

function setOptions(select, entries, selection = select.value) {
  select.replaceChildren(...entries.map(([value, text]) => new Option(text, value)));
  select.value = entries.some(([value]) => value === selection) ? selection : entries[0][0];
}

export function changeFeed(rows, original, next) {
  const index = original ? rows.findIndex(row => row.url === original.url) : -1;
  if (original && (index < 0 || Object.keys({...original,...rows[index]}).some(
      key => original[key] !== rows[index][key]))) throw Error('Feed changed. Refresh and try again.');
  if (!next) {
    if (!original || rows.length < 2) throw Error('Disable the last feed instead.');
    return rows.filter((_,i) => i !== index);
  }
  if (!next.publisher || next.category === 'Local' && !next.province) throw Error('Check publisher and coverage.');
  if (rows.some((row,i) => i !== index && row.url === next.url)) throw Error('Feed URL already exists.');
  const changed = original?.url !== next.url || original?.publisher !== next.publisher;
  const row = {...original, ...next};
  if (changed) {
    row.enabled = false;
    if (!['denied','restricted'].includes(row.usagePermission)) row.usagePermission = 'unverified';
    delete row.validation;
  }
  if (!original) return [...rows, row];
  if (Object.keys(next).every(key => original[key] === row[key])) throw Error('No changes to save.');
  return rows.map((entry,i) => i === index ? row : entry);
}

const allRegions = '*';

export function priorityFeeds({country, countryChanged, tools, read, save, check, current, message}) {
  const page = element('div', undefined, 'rss-page');
  const toolbar = element('div', undefined, 'rss-toolbar');
  const [countryLabel, countrySelect] = selectField('Country', Object.entries(countries).map(
    ([label, code]) => [code, code === 'US' ? 'United States' : label],
  ), country);
  const [statusLabel, statusSelect] = selectField('Status', [
    ['all', 'All feeds'], ['enabled', 'Enabled'], ['disabled', 'Disabled'],
  ], 'all');
  const searchLabel = element('label', 'Search feeds', 'rss-search');
  const search = element('input');
  search.type = 'search';
  search.placeholder = 'Publisher, region, category…';
  searchLabel.append(search);
  toolbar.append(countryLabel, statusLabel, searchLabel);
  const locationFilters = element('details', undefined, 'rss-tools rss-location-filters');
  const locationSummary = element('summary', 'Feed filters');
  const [provinceLabel, provinceSelect] = selectField('Province / region', [[allRegions, 'All provinces and regions']], allRegions);
  const [cityLabel, citySelect] = selectField('City', [['', 'All cities']], '');
  const locationControls = element('div', undefined, 'rss-location-controls');
  const [categoryLabel, categorySelect] = selectField('Category', [
    ['', 'All categories'], ...interests.map(value => [value, value]),
  ], '');
  const [testLabel, testSelect] = selectField('RSS test result', [
    ['', 'All results'], ['passed', 'Passed'], ['failed', 'Failed'],
    ['inconclusive', 'Inconclusive'], ['untested', 'Not tested'],
  ], '');
  locationControls.append(provinceLabel, cityLabel, categoryLabel, testLabel);
  locationFilters.append(locationSummary, locationControls);
  const summary = element('p', undefined, 'rss-summary');
  summary.setAttribute('role', 'status');
  const table = element('div', undefined, 'rss-table');
  const bulk = element('button', 'Test all matching feeds');
  bulk.type = 'button';
  const add = element('button', 'Add feed', 'rss-primary');
  add.type = 'button';
  add.onclick = () => editFeed();
  const buttons = element('div', undefined, 'rss-row-actions');
  buttons.append(add, bulk);
  page.append(toolbar, locationFilters, tools, summary, buttons, table);

  function editFeed(item) {
    const code = countrySelect.value;
    const countryName = countrySelect.selectedOptions[0].text;
    const dialog = element('dialog', undefined, 'rss-editor');
    const form = element('form');
    form.append(element('h3', (item ? 'Edit feed' : 'Add feed') + ' · ' + countryName));
    function input(label, value, maxLength) {
      const field = element('label', label);
      const control = element('input');
      control.value = value ?? '';
      control.maxLength = maxLength;
      control.required = true;
      field.append(control);
      form.append(field);
      return control;
    }
    const publisher = input('Publisher', item?.publisher, 120);
    const url = input('Feed URL', item?.url, 1000);
    url.type = 'url';
    const [categoryField, category] = selectField('News category', interests.map(v => [v,v]), item?.category);
    const regions = [...Object.entries(feedRegions).filter(([key]) =>
      countries[countryForRegion(key)] === code), ...priorityAreas.filter(([key]) => key.startsWith(code + '-'))];
    const labels = new Set(regions.map(([,label]) => label));
    if (item?.province) labels.add(item.province);
    const [regionField, region] = selectField('Province or region', [...labels].sort().map(v => [v,v]), item?.province);
    form.append(categoryField, regionField);
    const city = input('City (optional)', item?.city, 100);
    city.required = false;
    category.onchange = () => {
      regionField.hidden = city.parentElement.hidden = category.value !== 'Local';
    };
    category.onchange();
    const [gradeField, grade] = selectField('Feed priority',
      ['A','B','C','Low'].map(v => [v,v]), item?.low ? 'Low' : item?.grade);
    const error = element('p');
    error.setAttribute('role','alert');
    const actions = element('div', undefined, 'rss-row-actions');
    const submit = element('button', 'Save', 'rss-primary');
    const cancel = element('button', 'Cancel');
    cancel.type = 'button';
    cancel.onclick = () => dialog.close();
    actions.append(submit, cancel);
    if (item) {
      const remove = element('button', 'Remove feed');
      remove.type = 'button';
      remove.onclick = () => {
        if (confirm('Remove ' + item.publisher + ' from ' + countryName + '?')) void commit(true);
      };
      actions.append(remove);
    }
    form.append(gradeField, element('small','New sources and changed URLs or publishers require Enable after saving.'), error, actions);
    form.onsubmit = event => { event.preventDefault(); void commit(false); };
    async function commit(remove) {
      if (submit.disabled) return;
      submit.disabled = true;
      try {
        const local = category.value === 'Local';
        const next = remove ? null : {
          publisher:publisher.value.trim(), url:publicHttps(url.value.trim()), country:code,
          province:local ? region.value : '', city:local ? city.value.trim() : '',
          category:category.value, low:grade.value === 'Low',
          grade:grade.value === 'Low' ? item?.grade ?? 'C' : grade.value,
        };
        await save(code, previous => changeFeed(previous, item, next));
        if (item) testResults.delete(item.url);
        dialog.close();
        if (current() && countrySelect.value === code) await load();
        if (current()) message(remove ? 'Feed removed.' : 'Feed saved.');
      } catch (failure) {
        error.textContent = failure.message;
      } finally {
        submit.disabled = false;
      }
    }
    dialog.append(form);
    dialog.onclose = () => dialog.remove();
    page.append(dialog);
    dialog.showModal();
  }
  let rows = [];
  let generation = 0;
  let loading = false;
  let loadError = '';
  const testResults = new Map();
  const testsInProgress = new Set();

  function matchesProvince(item) {
    return provinceSelect.value === allRegions || feedLocationKey(item.province) === provinceSelect.value;
  }

  function updateCities() {
    const cities = feedLocationOptions(rows.filter(matchesProvince), 'city');
    setOptions(citySelect, [['', 'All cities'], ...cities]);
    citySelect.disabled = cities.length === 0;
  }

  function updateLocations() {
    const provinces = feedLocationOptions(rows, 'province');
    const nationwide = rows.some(row => !feedLocationKey(row.province));
    setOptions(provinceSelect, [[allRegions, 'All provinces and regions'],
      ...(nationwide && provinces.length ? [['', 'Nationwide']] : []), ...provinces]);
    provinceSelect.disabled = provinces.length === 0;
    updateCities();
  }

  let bulkRunning = false;
  function matchingRows() {
    const query = search.value.trim().toLowerCase();
    return rows.filter(item => {
      if (!matchesProvince(item) || citySelect.value && feedLocationKey(item.city) !== citySelect.value) return false;
      if (categorySelect.value && item.category !== categorySelect.value) return false;
      if (testSelect.value && (testResults.get(item.url)?.state ?? 'untested') !== testSelect.value) return false;
      const active = item.enabled === true;
      if (statusSelect.value !== 'all' && (statusSelect.value === 'enabled') !== active) return false;
      return [item.publisher, item.category, item.province, item.city, item.url]
        .some(value => String(value ?? '').toLowerCase().includes(query));
    });
  }

  async function testFeed(item) {
    if (testsInProgress.has(item.url)) return;
    testsInProgress.add(item.url);
    testResults.set(item.url, {state: 'testing', detail: 'Testing…'});
    if (current()) render();
    try {
      testResults.set(item.url, {state: 'passed', detail: await check(countrySelect.value, item.url)});
    } catch (error) {
      testResults.set(item.url, {
        state: error.name === 'FeedBrowserError' ? 'inconclusive' : 'failed',
        detail: error.message || 'Could not test this feed.',
      });
    } finally {
      testsInProgress.delete(item.url);
      if (current()) render();
    }
  }

  bulk.onclick = async () => {
    const selected = countrySelect.value;
    const queue = matchingRows().values();
    bulkRunning = true;
    bulk.textContent = 'Testing matching feeds…';
    render();
    try {
      await Promise.all(Array.from({length: 3}, async () => {
        while (current() && selected === countrySelect.value) {
          const next = queue.next();
          if (next.done) break;
          await testFeed(next.value);
        }
      }));
    } finally {
      bulkRunning = false;
      bulk.textContent = 'Test all matching feeds';
      if (current()) render();
    }
  };

  function render() {
    const selectedLocation = [
      provinceSelect.value !== allRegions ? provinceSelect.selectedOptions[0]?.textContent : '',
      citySelect.value ? citySelect.selectedOptions[0]?.textContent : '',
    ].filter(Boolean);
    locationSummary.textContent = ['Feed filters', ...selectedLocation].join(' · ');
    table.replaceChildren();
    if (loading || loadError) {
      bulk.disabled = true;
      summary.textContent = loading ? 'Loading feeds…' : loadError;
      return;
    }
    const matches = matchingRows();
    bulk.disabled = bulkRunning || !matches.length;
    const enabled = matches.filter(row => row.enabled === true).length;
    const count = matches.length === rows.length ? `${rows.length} feeds` : `${matches.length} of ${rows.length} feeds`;
    summary.textContent = `${count} · ${enabled} enabled · ${matches.length - enabled} disabled`;
    if (!matches.length) {
      table.append(element('p', rows.length ? 'No feeds match these filters.' : 'No feeds for this country. Import an Excel workbook to get started.', 'rss-empty'));
      return;
    }
    const head = element('div', undefined, 'rss-row rss-table-head');
    for (const column of ['Feed', 'Coverage', 'Priority', 'Status', 'Actions']) head.append(element('span', column));
    table.append(head);
    for (const item of matches) {
      const row = element('div', undefined, 'rss-row');
      const active = item.enabled === true;
      const source = element('div', undefined, 'rss-source');
      source.append(element('strong', item.publisher));
      try {
        const url = new URL(item.url);
        const link = element('a', url.hostname);
        link.href = publicHttps(item.url);
        link.target = '_blank';
        link.rel = 'noopener noreferrer';
        link.title = item.url;
        source.append(link);
      } catch {
        source.append(element('small', item.url));
      }
      const testResult = element('small', testResults.get(item.url)?.detail, 'rss-test-result');
      testResult.setAttribute('role', 'status');
      source.append(testResult);
      const coverage = element('div', undefined, 'rss-coverage');
      coverage.append(element('span', item.category), element('small',
        [item.province, item.city].filter(Boolean).join(' · ') || 'Nationwide'));
      const priority = element('span', item.low ? 'Low' : item.grade || '—', 'rss-priority');
      const state = element('span', active ? 'Enabled' : 'Disabled', active ? 'rss-state is-enabled' : 'rss-state');
      const button = element('button', active ? 'Disable' : 'Enable', active ? 'rss-toggle' : 'rss-toggle rss-primary');
      button.type = 'button';
      button.setAttribute('aria-label', (active ? 'Disable ' : 'Enable ') + item.publisher);
      const selectedCountry = countrySelect.value;
      button.onclick = async () => {
        button.disabled = true;
        try {
          await save(selectedCountry, items => updatePrioritySource(items, item, !active));
          if (current() && countrySelect.value === selectedCountry) await load();
          if (current()) message(item.publisher + (active ? ' disabled.' : ' enabled.'));
        } catch (error) {
          if (current()) message(error.message || 'Could not update this feed.');
        } finally {
          button.disabled = false;
        }
      };
      const test = element('button', 'Test RSS', 'rss-test');
      test.type = 'button';
      test.setAttribute('aria-label', 'Test RSS for ' + item.publisher);
      test.disabled = testsInProgress.has(item.url);
      test.onclick = () => testFeed(item);
      const result = testResults.get(item.url)?.state;
      if (result) {
        const badge = element('small', result[0].toUpperCase() + result.slice(1), 'rss-check ' + result);
        coverage.append(badge);
      }
      if (item.low) priority.classList.add('rss-defected');
      const actions = element('div', undefined, 'rss-row-actions');
      const edit = element('button', 'Edit', 'rss-test');
      edit.type = 'button';
      edit.setAttribute('aria-label', 'Edit ' + item.publisher);
      edit.onclick = () => editFeed(item);
      actions.append(button, test, edit);
      row.append(source, coverage, priority, state, actions);
      table.append(row);
    }
  }

  async function load() {
    const request = ++generation;
    const selected = countrySelect.value;
    loading = true;
    loadError = '';
    render();
    try {
      const incoming = await read(selected);
      if (current() && request === generation) {
        rows = incoming;
        updateLocations();
      }
    } catch (error) {
      if (current() && request === generation) loadError = error.message || 'Could not load these feeds. Change the country selection to retry.';
    } finally {
      if (current() && request === generation) {
        loading = false;
        render();
      }
    }
  }

  countrySelect.onchange = () => {
    countryChanged(countrySelect.value);
    rows = [];
    provinceSelect.value = allRegions;
    citySelect.value = '';
    updateLocations();
    message('');
    void load();
  };
  provinceSelect.onchange = () => {
    citySelect.value = '';
    updateCities();
    render();
  };
  categorySelect.onchange = testSelect.onchange = citySelect.onchange = statusSelect.onchange = search.oninput = render;
  updateLocations();
  void load();
  return page;
}
