// Keep workbook and rules tests at the former six-country volume without shipping URLs.
const sizes = {CA:[121,37], US:[339,86], IN:[281,48], GB:[166,73], AU:[180,108], NZ:[153,115]};

module.exports = function priorityFixture(country) {
  const [count, low] = sizes[country];
  return Array.from({length:count}, (_, i) => ({
    category:i % 2 ? 'National' : 'Trending', city:'', province:'', country,
    publisher:'Example ' + i, url:'https://example.org/' + country + '/' + i,
    grade:'ABC'[i % 3], low:i >= count - low,
  }));
};
