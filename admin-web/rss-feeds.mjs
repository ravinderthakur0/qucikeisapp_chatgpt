import {countries, updatePrioritySource} from './prioritized.mjs';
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
  for (const [key, text] of entries) select.add(new Option(text, key));
  select.value = value;
  label.append(select);
  return [label, select];
}

function enableDialog(item, enable) {
  const dialog = element('dialog', undefined, 'rss-enable-dialog');
  const form = element('form');
  const sample = element('input');
  sample.type = 'file';
  sample.accept = '.xml,.rss,.atom,application/xml,text/xml';
  const sampleLabel = element('label', 'Downloaded RSS XML (optional)');
  sampleLabel.append(sample);
  const confirmed = element('input');
  confirmed.type = 'checkbox';
  confirmed.required = true;
  const approval = element('label', undefined, 'rss-confirm');
  approval.append(confirmed, 'I confirm the coverage and permission to use this feed and its images commercially.');
  const error = element('p', undefined, 'rss-form-error');
  error.setAttribute('role', 'alert');
  const cancel = element('button', 'Cancel');
  cancel.type = 'button';
  cancel.onclick = () => dialog.close();
  const existing = item.usagePermission === 'approved' && item.healthStatus === 'verified' && item.validation;
  const submit = element('button', existing ? 'Enable feed' : 'Test and enable', 'rss-primary');
  submit.type = 'submit';
  const actions = element('div', undefined, 'actions');
  actions.append(cancel, submit);
  form.append(element('h3', 'Enable ' + item.publisher),
    element('p', [item.category, item.province, item.city].filter(Boolean).join(' · ')),
    element('p', item.url, 'rss-feed-url'));
  if (!existing) form.append(sampleLabel);
  form.append(approval, error, actions);
  dialog.setAttribute('aria-label', 'Enable ' + item.publisher);
  dialog.append(form);
  dialog.addEventListener('close', () => dialog.remove(), {once: true});
  form.onsubmit = async event => {
    event.preventDefault();
    submit.disabled = cancel.disabled = true;
    error.textContent = '';
    try {
      const url = publicHttps(item.url);
      const validation = existing || await checkFeed(url, sample.files[0]);
      await enable(validation);
      dialog.close();
    } catch (failure) {
      error.textContent = failure.message || 'Could not enable this feed.';
    } finally {
      submit.disabled = cancel.disabled = false;
    }
  };
  dialog.addEventListener('cancel', event => {
    if (submit.disabled) event.preventDefault();
  });
  return dialog;
}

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
  const summary = element('p', undefined, 'rss-summary');
  summary.setAttribute('role', 'status');
  const table = element('div', undefined, 'rss-table');
  page.append(toolbar, tools, summary, table);
  let rows = [];
  let generation = 0;
  let loading = false;
  let loadError = '';

  function render() {
    const enabled = rows.filter(row => row.enabled === true).length;
    summary.textContent = loading ? 'Loading feeds…' : loadError ||
      `${rows.length} feeds · ${enabled} enabled · ${rows.length - enabled} disabled`;
    table.replaceChildren();
    if (loading || loadError) return;
    const query = search.value.trim().toLowerCase();
    const matches = rows.filter(item => {
      const active = item.enabled === true;
      if (statusSelect.value !== 'all' && (statusSelect.value === 'enabled') !== active) return false;
      return [item.publisher, item.category, item.province, item.city, item.url]
        .some(value => String(value ?? '').toLowerCase().includes(query));
    });
    if (!matches.length) {
      table.append(element('p', rows.length ? 'No feeds match these filters.' : 'No feeds for this country. Import an Excel workbook to get started.', 'rss-empty'));
      return;
    }
    const head = element('div', undefined, 'rss-row rss-table-head');
    for (const column of ['Feed', 'Coverage', 'Priority', 'Status', 'Action']) head.append(element('span', column));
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
      const coverage = element('div', undefined, 'rss-coverage');
      coverage.append(element('span', item.category), element('small',
        [item.province, item.city].filter(Boolean).join(' · ') || 'Nationwide'));
      const priority = element('span', item.low ? 'Low' : item.grade || '—', 'rss-priority');
      const state = element('span', active ? 'Enabled' : 'Disabled', active ? 'rss-state is-enabled' : 'rss-state');
      const button = element('button', active ? 'Disable' : 'Enable', active ? 'rss-toggle' : 'rss-toggle rss-primary');
      button.type = 'button';
      button.setAttribute('aria-label', (active ? 'Disable ' : 'Enable ') + item.publisher);
      const selectedCountry = countrySelect.value;
      async function update(validation) {
        const fields = active ? {enabled: false} : {
          enabled: true, usagePermission: 'approved', healthStatus: 'verified', validation,
        };
        await save(selectedCountry, items => updatePrioritySource(items, item, fields));
        if (current() && countrySelect.value === selectedCountry) await load();
        if (current()) message(item.publisher + (active ? ' disabled.' : ' enabled.'));
      }
      button.onclick = async () => {
        if (!active) {
          const dialog = enableDialog(item, update);
          page.append(dialog);
          dialog.showModal();
          return;
        }
        button.disabled = true;
        try { await update(); }
        catch (error) { if (current()) message(error.message || 'Could not disable this feed.'); }
        finally { button.disabled = false; }
      };
      row.append(source, coverage, priority, state, button);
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
      if (current() && request === generation) rows = incoming;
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
    message('');
    void load();
  };
  statusSelect.onchange = search.oninput = render;
  void load();
  return page;
}
