"""Build the admin web app and inject the restricted Maps key into generated output only."""
import html
import os
from pathlib import Path
import subprocess
import sys
from urllib.parse import urlencode
root = Path(__file__).resolve().parents[1]
key = os.environ.get('GOOGLE_MAPS_API_KEY', '')
if not key:
    raise SystemExit('Set GOOGLE_MAPS_API_KEY to the HTTP-referrer restricted Maps JavaScript key.')
subprocess.run(['flutter', 'build', 'web', '--output=build/web', *sys.argv[1:]], cwd=root, check=True)
page = root / 'build/web/index.html'
url = 'https://maps.googleapis.com/maps/api/js?' + urlencode({'key': key})
page.write_text(page.read_text().replace('<!-- STOPIQ_MAPS_BOOTSTRAP -->', '<script src="' + html.escape(url, quote=True) + '"></script>'))
print('Built admin web app with Maps platform configuration. No key written to source files.')
