#!/usr/bin/env python3
"""Create the ignored local debug file without printing credentials."""
import getpass,json,os,sys
from pathlib import Path
if len(sys.argv)!=2:raise SystemExit('Usage: python3 tool/create_lefu_test_config.py /path/to/lefu.config')
content=Path(sys.argv[1]).expanduser().read_text()
key=getpass.getpass('LeFu AppKey (hidden): ').strip()
secret=getpass.getpass('LeFu AppSecret (hidden): ').strip()
if not key or not secret or not content:raise SystemExit('All three values are required.')
output=Path(__file__).resolve().parents[1]/'lefu.local.json'
if output.exists():raise SystemExit('lefu.local.json already exists; edit it locally or move it before regenerating.')
fd=os.open(output,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
with os.fdopen(fd,'w') as file:json.dump({'LEFU_LOCAL_TEST':True,'LEFU_APP_KEY':key,'LEFU_APP_SECRET':secret,'LEFU_CONFIG_CONTENT':content},file,indent=2)
print('Created local debug configuration: '+str(output))
