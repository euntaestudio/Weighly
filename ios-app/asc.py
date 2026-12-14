# © 2026 Euntae Studio. All rights reserved.
# App Store Connect API helper for the TestFlight workflow.
# Reads ASC_ISSUER_ID, ASC_KEY_ID and the key file path (ASC_KEY_PATH) from the environment.
# `prepare`: checks the key, makes sure both bundle IDs exist with App Groups on,
#            and writes team_id and app_exists to $GITHUB_OUTPUT.
# `sign`:    makes a temporary distribution certificate (key stays on the runner) and
#            App Store profiles for the app and the widget, and installs them.
# `cleanup`: revokes that certificate and deletes the profiles (runs even if the build fails).
# A fresh certificate per run keeps the account under Apple's certificate limit
# and needs no Mac. Builds already uploaded keep working after the revoke.
import base64, json, os, plistlib, subprocess, sys, time, urllib.error, urllib.request
import jwt  # PyJWT

API = 'https://api.appstoreconnect.apple.com/v1'
IDS = [('com.euntaestudio.weighly', 'Weighly'), ('com.euntaestudio.weighly.widget', 'Weighly Widget')]
GROUP = 'group.com.euntaestudio.weighly'
PROFILES = {'com.euntaestudio.weighly': 'Weighly CI App', 'com.euntaestudio.weighly.widget': 'Weighly CI Widget'}
WORK = os.path.join(os.environ.get('RUNNER_TEMP', '/tmp'), 'sign')
STATE = os.path.join(WORK, 'state.json')
OPENSSL = '/usr/bin/openssl'  # macOS LibreSSL: its .p12 files import cleanly into the keychain


def token():
    with open(os.environ['ASC_KEY_PATH']) as f:
        key = f.read()
    now = int(time.time())
    return jwt.encode({'iss': os.environ['ASC_ISSUER_ID'], 'iat': now, 'exp': now + 600, 'aud': 'appstoreconnect-v1'},
                      key, algorithm='ES256', headers={'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'})


def call(method, path, body=None, tries=3):
    for i in range(tries):
        try:
            return _call(method, path, body)
        except SystemExit:
            if i == tries - 1:
                raise
            time.sleep(10)  # Apple sometimes refuses a fresh token for a moment (seen as a 401 after a long upload)


def _call(method, path, body=None):
    req = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={'Authorization': 'Bearer ' + token(), 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        msg = e.read().decode()
        if e.code == 401:
            sys.exit('API key was refused (401). Check ASC_ISSUER_ID, ASC_KEY_ID and ASC_KEY_P8.\n' + msg)
        if e.code == 403:
            sys.exit('API key has no permission for this (403). The key role may need to be Admin.\n' + msg)
        sys.exit(f'{method} {path} failed ({e.code}):\n{msg}')


def ensure_bundle(identifier, name):
    found = call('GET', f'/bundleIds?filter[identifier]={identifier}&include=bundleIdCapabilities')
    bid = next((d for d in found['data'] if d['attributes']['identifier'] == identifier), None)
    if bid:
        print(f'bundle ID exists: {identifier}')
        caps = [c['attributes']['capabilityType'] for c in found.get('included', []) if c['type'] == 'bundleIdCapabilities']
    else:
        bid = call('POST', '/bundleIds', {'data': {'type': 'bundleIds', 'attributes': {
            'identifier': identifier, 'name': name, 'platform': 'IOS'}}})['data']
        print(f'bundle ID created: {identifier}')
        caps = []
    if 'APP_GROUPS' not in caps:
        call('POST', '/bundleIdCapabilities', {'data': {'type': 'bundleIdCapabilities',
             'attributes': {'capabilityType': 'APP_GROUPS'},
             'relationships': {'bundleId': {'data': {'type': 'bundleIds', 'id': bid['id']}}}}})
        print(f'App Groups turned on: {identifier}')
    return bid['attributes']['seedId']


def prepare():
    team = None
    for identifier, name in IDS:
        team = ensure_bundle(identifier, name)
    apps = call('GET', f'/apps?filter[bundleId]={IDS[0][0]}')['data']
    exists = any(a['attributes']['bundleId'] == IDS[0][0] for a in apps)
    print('team ID found' if team else 'team ID missing')
    print('app record in App Store Connect: ' + ('yes' if exists else 'not yet'))
    with open(os.environ['GITHUB_OUTPUT'], 'a') as f:
        f.write(f'team_id={team}\napp_exists={"true" if exists else "false"}\n')


def run(*cmd):
    subprocess.run(cmd, check=True, cwd=WORK)


def bundle_id(identifier):
    data = call('GET', f'/bundleIds?filter[identifier]={identifier}')['data']
    return next(d['id'] for d in data if d['attributes']['identifier'] == identifier)


def sign():
    os.makedirs(WORK, exist_ok=True)
    # leftovers from a run that was cut off
    for p in call('GET', '/profiles?limit=200')['data']:
        if p['attributes']['name'] in PROFILES.values():
            call('DELETE', f"/profiles/{p['id']}")
    # 1. private key and request stay here; Apple only sees the request
    run(OPENSSL, 'genrsa', '-out', 'key.pem', '2048')
    run(OPENSSL, 'req', '-new', '-key', 'key.pem', '-out', 'req.csr', '-subj', '/CN=Weighly CI')
    csr = open(os.path.join(WORK, 'req.csr')).read()
    cert = call('POST', '/certificates', {'data': {'type': 'certificates', 'attributes': {
        'certificateType': 'DISTRIBUTION', 'csrContent': csr}}})['data']
    state = {'certificate': cert['id'], 'profiles': []}
    json.dump(state, open(STATE, 'w'))
    print('temporary distribution certificate made')
    open(os.path.join(WORK, 'cert.cer'), 'wb').write(base64.b64decode(cert['attributes']['certificateContent']))
    run(OPENSSL, 'x509', '-inform', 'DER', '-in', 'cert.cer', '-out', 'cert.pem')
    run(OPENSSL, 'pkcs12', '-export', '-inkey', 'key.pem', '-in', 'cert.pem', '-out', 'sign.p12', '-passout', 'pass:weighly')
    # 2. App Store profiles (no devices needed)
    dirs = [os.path.expanduser('~/Library/MobileDevice/Provisioning Profiles'),
            os.path.expanduser('~/Library/Developer/Xcode/UserData/Provisioning Profiles')]
    for d in dirs:
        os.makedirs(d, exist_ok=True)
    for identifier, name in PROFILES.items():
        prof = call('POST', '/profiles', {'data': {'type': 'profiles',
            'attributes': {'name': name, 'profileType': 'IOS_APP_STORE'},
            'relationships': {'bundleId': {'data': {'type': 'bundleIds', 'id': bundle_id(identifier)}},
                              'certificates': {'data': [{'type': 'certificates', 'id': cert['id']}]}}}})['data']
        state['profiles'].append(prof['id'])
        json.dump(state, open(STATE, 'w'))
        content = base64.b64decode(prof['attributes']['profileContent'])
        for d in dirs:
            open(os.path.join(d, prof['attributes']['uuid'] + '.mobileprovision'), 'wb').write(content)
        decoded = subprocess.run(['security', 'cms', '-D'], input=content, capture_output=True, check=True).stdout
        groups = plistlib.loads(decoded)['Entitlements'].get('com.apple.security.application-groups', [])
        if GROUP not in groups:
            sys.exit(f'The profile for {identifier} has no App Group. On developer.apple.com, create '
                     f'{GROUP} and turn it on for {identifier} (App Groups > Configure), then run again.')
        print(f'profile made: {name}')


def cleanup():
    if not os.path.exists(STATE):
        return
    state = json.load(open(STATE))
    for pid in state['profiles']:
        call('DELETE', f'/profiles/{pid}')
    call('DELETE', f"/certificates/{state['certificate']}")
    print('temporary certificate revoked and profiles deleted')


if __name__ == '__main__':
    {'prepare': prepare, 'sign': sign, 'cleanup': cleanup}[sys.argv[1]]()
