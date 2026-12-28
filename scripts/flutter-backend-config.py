"""Write only Firebase client options to the ephemeral build directory."""
import argparse
import json
import os
import plistlib
import re
from pathlib import Path
from urllib.parse import urlsplit

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('platform', choices=('android', 'ios'))
parser.add_argument('output', type=Path)
parser.add_argument('--client-file', type=Path)
parser.add_argument('--android-distribution', choices=('integration', 'production'),
                    default=os.getenv('QUICKIES_ANDROID_DISTRIBUTION', 'integration'))
args = parser.parse_args()

android_registrations = {
    'integration': ('online.quickies.migration.quickies.finaltest',
                    '1:493413811669:android:efbc492a9ff9804f9fa95c'),
    'production': ('com.aistudio.quickiesnews.krxvpz',
                   '1:493413811669:android:4bd777fd72453c8d9fa95c'),
}
ios_registration = '1:493413811669:ios:954815466199b1f19fa95c'
if args.android_distribution not in android_registrations:
    parser.error('Unexpected Android distribution for Firebase')
android_package, android_app_id = android_registrations[args.android_distribution]
expected_app_id = android_app_id if args.platform == 'android' else ios_registration

def read_client(platform, path):
    if platform == 'android':
        registration = json.loads(path.read_text(encoding='utf-8-sig'))
        project = registration['project_info']
        matches = [client for client in registration['client']
                   if client['client_info']['android_client_info']['package_name']
                   == android_package]
        if len(matches) != 1 or len(matches[0]['api_key']) != 1:
            raise ValueError('Expected one Android registration and client key')
        client = matches[0]
        return (project['project_id'], project['project_number'],
                client['client_info']['mobilesdk_app_id'], client['api_key'][0]['current_key'])
    with path.open('rb') as file:
        registration = plistlib.load(file)
    if registration['BUNDLE_ID'] != 'online.quickies.migration.quickies':
        raise ValueError('Unexpected iOS bundle identifier')
    return tuple(registration[key] for key in
                 ('PROJECT_ID', 'GCM_SENDER_ID', 'GOOGLE_APP_ID', 'API_KEY'))


options = {key: os.environ[key] for key in (
    'QUICKIES_FIREBASE_APP_ID', 'QUICKIES_FIREBASE_API_KEY',
    'QUICKIES_FIREBASE_SENDER_ID', 'QUICKIES_RSS_REPORT_URL',
    'QUICKIES_RSS_PUSH', 'QUICKIES_RSS_REPORTS',
) if os.environ.get(key)}
if args.client_file:
    try:
        project, sender, app_id, key = read_client(args.platform, args.client_file)
        if project != 'quickiesnewsapp':
            raise ValueError('Unexpected Firebase project')
        options.update(QUICKIES_FIREBASE_SENDER_ID=sender,
                       QUICKIES_FIREBASE_APP_ID=app_id, QUICKIES_FIREBASE_API_KEY=key)
    except (OSError, KeyError, TypeError, ValueError, plistlib.InvalidFileException):
        raise SystemExit('Firebase client file is unreadable or has unexpected registration data') from None

if args.client_file or os.environ.get("QUICKIES_SANDBOX") == "true" or any(options.get(flag) == 'true' for flag in ('QUICKIES_RSS_PUSH', 'QUICKIES_RSS_REPORTS')):
    sender = options.get('QUICKIES_FIREBASE_SENDER_ID')
    if (sender != '493413811669'
            or options.get('QUICKIES_FIREBASE_APP_ID') != expected_app_id
            or not re.fullmatch(r'AIza[\w-]{35}', options.get('QUICKIES_FIREBASE_API_KEY', ''))):
        raise SystemExit('Missing or invalid Quickies Firebase client registration')
    if 'QUICKIES_RSS_REPORT_URL' in options:
        url = urlsplit(options['QUICKIES_RSS_REPORT_URL'])
        if (url.scheme != 'https' or not url.hostname or url.username or url.password
                or url.query or url.fragment or url.path != '/reportRssHealth'):
            raise SystemExit('Invalid reporting endpoint')
else:
    options = {}
args.output.write_text(json.dumps(options), encoding='utf-8')
