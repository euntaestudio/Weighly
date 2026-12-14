# © 2026 Euntae Studio. All rights reserved.
# App Store Connect API helper for the TestFlight workflow.
# Reads ASC_ISSUER_ID, ASC_KEY_ID and the key file path (ASC_KEY_PATH) from the environment.
# `prepare`: checks the key, makes sure both bundle IDs exist with App Groups on,
#            and writes team_id and app_exists to $GITHUB_OUTPUT.
import json, os, sys, time, urllib.error, urllib.request
import jwt  # PyJWT

API = 'https://api.appstoreconnect.apple.com/v1'
IDS = [('com.euntaestudio.weighly', 'Weighly'), ('com.euntaestudio.weighly.widget', 'Weighly Widget')]


def token():
    with open(os.environ['ASC_KEY_PATH']) as f:
        key = f.read()
    now = int(time.time())
    return jwt.encode({'iss': os.environ['ASC_ISSUER_ID'], 'iat': now, 'exp': now + 600, 'aud': 'appstoreconnect-v1'},
                      key, algorithm='ES256', headers={'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'})


def call(method, path, body=None):
    req = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body else None,
                                 headers={'Authorization': 'Bearer ' + token(), 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req) as r:
            return json.load(r)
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


if __name__ == '__main__':
    {'prepare': prepare}[sys.argv[1]]()
