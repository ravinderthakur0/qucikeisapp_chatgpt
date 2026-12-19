import json, sys, zipfile
from pathlib import Path
for archive in sys.argv[1:]:
    with zipfile.ZipFile(archive) as package:
        assert package.testzip() is None
        prefix = 'base/' if archive.endswith('.aab') else ''
        urls = set()
        low = 0
        for country in ('CA', 'US', 'IN', 'GB', 'AU', 'NZ'):
            name = f'assets/news/rss-{country}.json'
            data = package.read(prefix+'assets/flutter_assets/'+name)
            assert data == Path('flutter_app', name).read_bytes()
            for item in json.loads(data):
                assert item['country'] == country and item['url'] not in urls
                assert item['grade'] in ('A','B','C')
                urls.add(item['url'])
                low += item['low']
        assert len(urls) == 1241 and low == 467
        assert not any(n.endswith('default-feeds.json') for n in package.namelist())
        print(archive, 'verified 774 primary, 467 fallback')
