"""Write only Firebase client options to the ephemeral build directory."""
import json
import os
import re
import sys
from pathlib import Path
from urllib.parse import urlsplit

platform, filename = sys.argv[1:]
options = {key: os.environ[key] for key in (
    'QUICKIES_FIREBASE_APP_ID', 'QUICKIES_FIREBASE_API_KEY',
    'QUICKIES_FIREBASE_SENDER_ID', 'QUICKIES_RSS_REPORT_URL',
    'QUICKIES_RSS_PUSH', 'QUICKIES_RSS_REPORTS',
) if os.environ.get(key)}
if any(options.get(flag) == 'true' for flag in ('QUICKIES_RSS_PUSH', 'QUICKIES_RSS_REPORTS')):
    sender = options.get('QUICKIES_FIREBASE_SENDER_ID')
    if (platform not in ('android', 'ios') or sender != '493413811669'
            or not re.fullmatch(f'1:{sender}:{platform}:[a-f0-9]+', options.get('QUICKIES_FIREBASE_APP_ID', ''))
            or not re.fullmatch(r'AIza[\w-]{35}', options.get('QUICKIES_FIREBASE_API_KEY', ''))):
        raise SystemExit('Missing or invalid Quickies Firebase client registration')
    if 'QUICKIES_RSS_REPORT_URL' in options:
        url = urlsplit(options['QUICKIES_RSS_REPORT_URL'])
        if (url.scheme != 'https' or not url.hostname or url.username or url.password
                or url.query or url.fragment or url.path != '/reportRssHealth'):
            raise SystemExit('Invalid reporting endpoint')
else:
    options = {}
Path(filename).write_text(json.dumps(options), encoding='utf-8')
