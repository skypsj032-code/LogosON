"""Dismiss emulator OS UI/launcher ANRs, never an app ANR."""
import re
import sys
import xml.etree.ElementTree as ET
try:
    nodes=list(ET.parse(sys.argv[1]).iter('node'))
    system_anr=False
    for n in nodes:
        text=n.get('text','')
        if text.endswith("isn't responding") and n.get('package','') in (
                'android', 'com.android.systemui', 'com.google.android.apps.nexuslauncher',
                'com.android.launcher3', 'com.android.launcher'):
            system_anr=True
    if system_anr:
        for n in nodes:
            if n.get('text')=='Wait':
                b=[int(x) for x in re.findall(r'\d+',n.get('bounds',''))]
                if len(b)==4:
                    print((b[0]+b[2])//2,(b[1]+b[3])//2)
                    break
except (OSError,ET.ParseError):
    pass
