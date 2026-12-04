#!/usr/bin/env python3
"""Generate host-cutover rules that cannot confuse an ERP role with legacy transport claims."""
from pathlib import Path
root=Path(__file__).resolve().parents[2]
out=root/'integrations/vidyanexus/strict-rules';out.mkdir(parents=True,exist_ok=True)
for name in ['firestore.rules','storage.rules','database.rules.json']:
 text=(root/name).read_text().replace("request.auth.token.get('transport', request.auth.token)","request.auth.token.get('transport', {})").replace('(auth.token.transport != null ? auth.token.transport : auth.token)','auth.token.transport')
 (out/name).write_text(text)
