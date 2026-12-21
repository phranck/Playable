#!/usr/bin/env python3
"""Listens to the Parse LiveQuery socket the app subscribes to, and prints every event.

Exists because nothing else shows from outside the app whether the server is sending. Run it while a
podcast is broadcasting, when its listener count moves on its own, or while somebody
switches a staging podcast by hand, and silence is then an answer rather than an absence of news.

    python3 -m venv /tmp/ws-venv && /tmp/ws-venv/bin/pip install websockets
    /tmp/ws-venv/bin/python Scripts/livequery-probe.py 300
    /tmp/ws-venv/bin/python Scripts/livequery-probe.py 300 staging

The first argument is how long to wait for the next message, in seconds. The second picks the backend,
production unless it says staging.
"""

import asyncio, json, plistlib, sys, datetime, websockets

# The positions in the Backends array, which carries staging first and production second, as
# LWBackendSwitch.m reads it.
STAGING, PRODUCTION = 0, 1

backend = STAGING if (len(sys.argv) > 2 and sys.argv[2] == "staging") else PRODUCTION
with open("App/macOS/Supporting Files/Parse.plist", "rb") as file:
    configuration = plistlib.load(file)

# The file is either a dictionary holding the array under Backends, or, in its older shape, the array
# alone. LWBackendSwitch.m reads both.
backends = configuration["Backends"] if isinstance(configuration, dict) else configuration
entry = backends[backend]
url = entry["ParseServerUrl"].replace("https://", "wss://").replace("http://", "ws://")
seconds = int(sys.argv[1]) if len(sys.argv) > 1 else 45

def stamp(): return datetime.datetime.now().strftime("%H:%M:%S")

async def main():
    print(f"{stamp()}  connecting to {url}", flush=True)
    async with websockets.connect(url) as socket:
        await socket.send(json.dumps({"op": "connect", "applicationId": entry["ParseApplicationId"], "clientKey": entry["ParseClientKey"]}))
        await socket.send(json.dumps({"op": "subscribe", "requestId": 1, "query": {"className": "Channel", "where": {"isEnabled": True}}}))
        events = 0
        try:
            while True:
                message = json.loads(await asyncio.wait_for(socket.recv(), timeout=seconds))
                operation = message.get("op")
                if operation in ("connected", "subscribed"):
                    print(f"{stamp()}  {operation}", flush=True)
                elif operation == "error":
                    print(f"{stamp()}  ERROR {message.get('code')}: {message.get('error')}", flush=True)
                else:
                    events += 1
                    channel = message.get("object", {})
                    print(f"{stamp()}  {operation}  {channel.get('name')}  state={channel.get('state')} listeners={channel.get('listenerCount')}", flush=True)
        except asyncio.TimeoutError:
            print(f"{stamp()}  {seconds}s without another message, {events} events in total", flush=True)

asyncio.run(main())
