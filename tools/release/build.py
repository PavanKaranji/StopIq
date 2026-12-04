#!/usr/bin/env python3
"""Compile only. Never uploads, deploys, sends pushes or changes cloud state."""
import argparse, json, pathlib, subprocess, sys, shlex
p=argparse.ArgumentParser();p.add_argument('environment',choices=['dev','staging','prod']);p.add_argument('target',choices=['apk','appbundle','ios','ipa','web']);p.add_argument('--config',required=True);p.add_argument('--execute',action='store_true');p.add_argument('--simulator',action='store_true');a=p.parse_args()
root=pathlib.Path(__file__).resolve().parents[2];config=pathlib.Path(a.config).resolve();d=json.loads(config.read_text());project=d.get('FIREBASE_PROJECT_ID','')
if d.get('APP_ENV')!=a.environment:sys.exit('APP_ENV mismatch')
if a.environment=='dev':
 if project!='demo-stopiq' or str(d.get('USE_FIREBASE_EMULATORS')).lower()!='true':sys.exit('Dev must use demo-stopiq emulators')
else:
 if not project or project.startswith(('demo-','REPLACE')) or str(d.get('USE_FIREBASE_EMULATORS')).lower()!='false':sys.exit('Explicit real project configuration required')
 if a.target in ['apk','appbundle']:
  native=json.loads((root/'mobile/android/app/google-services.json').read_text())
  if native['project_info']['project_id']!=project:sys.exit('Android Firebase project mismatch; install the correct flavor config first')
 if a.target in ['ios','ipa']:
  import plistlib
  native=plistlib.loads((root/'mobile/ios/Runner/GoogleService-Info.plist').read_bytes())
  if native['PROJECT_ID']!=project:sys.exit('Apple Firebase project mismatch; install correct flavor config first')
 if a.target in ['apk','appbundle'] and not (root/'mobile/android/key.properties').exists():sys.exit('Release signing key.properties is required')
cmd=['flutter','build',a.target,'--dart-define-from-file='+str(config)]
if a.environment=='dev' and a.target in ['apk','ios']:cmd+=['--debug']
if a.simulator:
 if a.target!='ios':sys.exit('--simulator only supports ios')
 cmd+=['--simulator','--no-codesign','--debug'] if '--debug' not in cmd else ['--simulator','--no-codesign']
print('Compile plan:', shlex.join(cmd))
if a.execute:subprocess.run(cmd,cwd=root/'mobile',check=True)
