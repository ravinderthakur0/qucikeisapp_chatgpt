import {countries, feedLocationKey, feedLocationOptions, updatePrioritySource} from './prioritized.mjs';
import {checkFeed, publicHttps} from './validation.mjs';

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

const allRegions = '*';

export function priorityFeeds({country, countryChanged, tools, read, save, current, message}) {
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
  const locationSummary = element('summary', 'Filter by location');
  const [provinceLabel, provinceSelect] = selectField('Province / region', [[allRegions, 'All provinces and regions']], allRegions);
  const [cityLabel, citySelect] = selectField('City', [['', 'All cities']], '');
  const locationControls = element('div', undefined, 'rss-location-controls');
  locationControls.append(provinceLabel, cityLabel);
  locationFilters.append(locationSummary, locationControls);
  const summary = element('p', undefined, 'rss-summary');
  summary.setAttribute('role', 'status');
  const table = element('div', undefined, 'rss-table');
  page.append(toolbar, locationFilters, tools, summary, table);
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

  function render() {
    const selectedLocation = [
      provinceSelect.value !== allRegions ? provinceSelect.selectedOptions[0]?.textContent : '',
      citySelect.value ? citySelect.selectedOptions[0]?.textContent : '',
    ].filter(Boolean);
    locationSummary.textContent = ['Filter by location', ...selectedLocation].join(' · ');
    table.replaceChildren();
    if (loading || loadError) {
      summary.textContent = loading ? 'Loading feeds…' : loadError;
      return;
    }
    const query = search.value.trim().toLowerCase();
    const matches = rows.filter(item => {
      if (!matchesProvince(item) || citySelect.value && feedLocationKey(item.city) !== citySelect.value) return false;
      const active = item.enabled === true;
      if (statusSelect.value !== 'all' && (statusSelect.value === 'enabled') !== active) return false;
      return [item.publisher, item.category, item.province, item.city, item.url]
        .some(value => String(value ?? '').toLowerCase().includes(query));
    });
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
      const testResult = element('small', testResults.get(item.url), 'rss-test-result');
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
      test.onclick = async () => {
        test.disabled = true;
        testsInProgress.add(item.url);
        testResults.set(item.url, 'Testing…');
        testResult.textContent = 'Testing…';
        let result;
        try {
          result = await checkFeed(item.url);
        } catch (error) {
          result = error.message || 'Could not test this feed.';
        } finally {
          test.disabled = false;
          testsInProgress.delete(item.url);
          testResults.set(item.url, result);
          testResult.textContent = result;
          if (current() && !testResult.isConnected) render();
        }
      };
      const actions = element('div', undefined, 'rss-row-actions');
      actions.append(button, test);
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
  citySelect.onchange = statusSelect.onchange = search.oninput = render;
  updateLocations();
  void load();
  return page;
}
