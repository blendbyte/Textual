#!/usr/bin/env python3
#
# A minimal IRC server on 127.0.0.1 that plays one scenario to the client
# that connects, for cases a real server won't produce. It logs every line
# in both directions and ends with a RESULT line saying whether the client
# behaved correctly.
#
# Usage: Development/dev scripted <scenario> [--port 6680]
#        Development/dev scripted --list

import argparse
import asyncio
import datetime
import os
import re
import ssl
import struct
import sys
import time

SERVER = "scripted.textual.test"
SERVICES_HOST = "services.textual.test"

# The local Ergo server's self-signed certificate (Development/dev server start)
# Ergo's certificate, from the data folder of Development/dev
CERTIFICATE_DIRECTORY = os.path.join(os.environ.get("TEXTUAL_DEV_DATA") or os.path.expanduser("~/Library/Application Support/Textual Development"), "ergo")

# With -TextualDevAllowLocalFileOffers and no download folder set, Textual Dev
# saves into its own container: it has no access to ~/Downloads
DOWNLOADS = os.path.expanduser("~/Library/Containers/com.textualapp.app.dev/Data/Textual Dev Downloads")


def log(direction, line):
	print(f"{time.strftime('%H:%M:%S')} {direction} {line[:300]}{'…' if len(line) > 300 else ''}", flush=True)


class Client:
	def __init__(self, reader, writer):
		self.reader = reader
		self.writer = writer
		self.nickname = "*"
		self.received = []  # lines from the client after registration
		self.registration_lines = []  # lines from the client until registration
		self.isupport_extra = ""  # more ISUPPORT tokens for the welcome

	async def send(self, line):
		log(">>", line)
		self.writer.write((line + "\r\n").encode())
		await self.writer.drain()

	async def send_raw(self, data):
		log(">>", f"<{len(data)} bytes without a line break>")
		self.writer.write(data)
		await self.writer.drain()

	async def read_line(self):
		try:
			data = await self.reader.readline()
		except ConnectionResetError:
			return None
		if not data:
			return None
		line = data.decode(errors="replace").rstrip("\r\n")
		log("<<", line)
		return line

	async def register(self):
		user_received = False

		while self.nickname == "*" or not user_received:
			line = await self.read_line()
			if line is None:
				return False

			command, _, rest = line.partition(" ")
			command = command.upper()

			if command == "CAP" and rest.startswith("LS"):
				await self.send(f":{SERVER} CAP * LS :")
			elif command == "NICK":
				self.nickname = rest.lstrip(":")
			elif command == "USER":
				user_received = True

		await self.welcome()

		return True

	async def register_with_capabilities(self, capabilities, server_name=SERVER, welcome_prefix=""):
		"""Register like a CAP 302 server that offers capabilities (one LS line)
		and acknowledges whatever the client requests."""
		seen = set()

		while True:
			line = await self.read_line()
			if line is None:
				return False

			self.registration_lines.append(line)

			command, _, rest = line.partition(" ")
			command = command.upper()
			seen.add(command)

			if command == "CAP" and rest.upper().startswith("LS"):
				await self.send(f":{server_name} CAP * LS :{capabilities}")
			elif command == "CAP" and rest.upper().startswith("REQ"):
				requested = rest.split(" ", 1)[1].lstrip(":")
				await self.send(f":{server_name} CAP * ACK :{requested}")
			elif command == "CAP" and rest.upper().startswith("END"):
				if "NICK" in seen and "USER" in seen:
					break
			elif command == "AUTHENTICATE":
				# Any SASL PLAIN login succeeds (offer "sasl" to get here)
				if rest.upper() == "PLAIN":
					await self.send("AUTHENTICATE +")
				else:
					import base64
					try:
						account = base64.b64decode(rest).split(b"\0")[1].decode()
					except Exception:
						account = "user"
					self.sasl_account = account
					await self.send(f":{server_name} 900 {self.nickname} {self.nickname}!user@client.textual.test {account} :You are now logged in as {account}")
					await self.send(f":{server_name} 903 {self.nickname} :SASL authentication successful")
			elif command == "NICK":
				self.nickname = rest.lstrip(":")

		await self.welcome(welcome_prefix)

		return True

	async def welcome(self, prefix=""):
		for line in [
			f":{SERVER} 001 {self.nickname} :Welcome to the scripted test server",
			f":{SERVER} 002 {self.nickname} :Your host is {SERVER}",
			f":{SERVER} 003 {self.nickname} :This server was created today",
			f":{SERVER} 004 {self.nickname} {SERVER} scripted io bklov",
			f":{SERVER} 005 {self.nickname} CHANTYPES=# PREFIX=(ov)@+ NETWORK=TextualScripted {self.isupport_extra}".rstrip() + " :are supported by this server",
			f":{SERVER} 422 {self.nickname} :MOTD File is missing",
		]:
			await self.send(prefix + line)

	async def collect(self, seconds):
		"""Answer PINGs and JOINs and record what the client sends for a while."""
		end = time.monotonic() + seconds

		while (remaining := end - time.monotonic()) > 0:
			try:
				line = await asyncio.wait_for(self.read_line(), remaining)
			except asyncio.TimeoutError:
				break

			if line is None:
				return False

			self.received.append(line)

			command, _, rest = line.partition(" ")
			command = command.upper()

			if command == "PING":
				await self.send(f":{SERVER} PONG {SERVER} {rest}")
			elif command == "JOIN":
				for channel in rest.split(" ")[0].lstrip(":").split(","):
					await self.send(f":{self.nickname}!user@client.textual.test JOIN {channel}")
					await self.send(f":{SERVER} 353 {self.nickname} = {channel} :{self.nickname}")
					await self.send(f":{SERVER} 366 {self.nickname} {channel} :End of /NAMES list.")

		return True

	def sent(self, predicate):
		return [line for line in self.received if predicate(line)]

	async def is_alive(self, token):
		"""PING the client and wait for its PONG."""
		await self.send(f"PING :{token}")

		end = time.monotonic() + 5

		while (remaining := end - time.monotonic()) > 0:
			count = len(self.received)

			if not await self.collect(min(remaining, 0.5)):
				return False

			if any(line.upper().startswith("PONG") and token in line for line in self.received[count:]):
				return True

		return False


class Events:
	"""Connections after the first one, for scenarios that make the client reconnect."""
	reconnected = None
	reconnected_with_tls = None


def result(passed, message):
	print(f"RESULT: {'PASS' if passed else 'FAIL'}: {message}", flush=True)


def check(message):
	"""What the server can't tell: to be checked by looking at the client."""
	print(f"CHECK: {message}", flush=True)


# MARK: - Scenarios

async def scenario_idle(client):
	"""Register the client and keep the connection open (Ctrl-C to stop)."""
	while await client.collect(3600):
		pass


async def scenario_nickserv_spoof(client):
	"""NickServ asks to identify: first from the services host (trusted on first use
	and saved as the NickServ Host), then from another host (refused), then from the
	services host again. Within 8 seconds of connecting, run
	"Development/dev config nicknamePassword=test"."""
	await client.collect(8)

	notice = "This nickname is registered. Please choose a different nickname, or identify via /msg NickServ identify <password>."
	identify = lambda line: line.upper().startswith("PRIVMSG NICKSERV ") and "IDENTIFY" in line.upper()

	await client.send(f":NickServ!NickServ@{SERVICES_HOST} NOTICE {client.nickname} :{notice}")
	await client.collect(3)

	result(len(client.sent(identify)) == 1, f"first NickServ ({SERVICES_HOST}) trusted: password sent")

	# Textual waits for NickServ's answer before it would identify again
	await client.send(f":NickServ!NickServ@{SERVICES_HOST} NOTICE {client.nickname} :You are now identified for {client.nickname}.")
	await client.collect(2)

	await client.send(f":NickServ!NickServ@attacker.test NOTICE {client.nickname} :{notice}")
	await client.collect(3)

	result(len(client.sent(identify)) == 1, "no password sent to NickServ from attacker.test")

	await client.send(f":NickServ!NickServ@{SERVICES_HOST} NOTICE {client.nickname} :{notice}")
	await client.collect(3)

	result(len(client.sent(identify)) == 2, f"password sent again to NickServ from {SERVICES_HOST}")


async def scenario_silent_echo(client):
	"""echo-message and znc.in/playback without SASL: the server echoes every
	PRIVMSG and NOTICE. Within 8 seconds of connecting, run
	"Development/dev config nicknamePassword=test". NickServ then asks to
	identify. Checked here: the password and a playback request were sent. To
	look at: no NickServ or *playback query opened, and the password shows
	nowhere (console included)."""
	if not await client.register_with_capabilities("echo-message znc.in/playback server-time message-tags"):
		return

	nick = client.nickname

	async def echo_for(seconds):
		end = time.monotonic() + seconds
		while (remaining := end - time.monotonic()) > 0:
			try:
				line = await asyncio.wait_for(client.read_line(), remaining)
			except asyncio.TimeoutError:
				break
			if line is None:
				return False
			client.received.append(line)
			command, _, rest = line.partition(" ")
			if command.upper() == "PING":
				await client.send(f":{SERVER} PONG {SERVER} {rest}")
			elif command.upper() in ("PRIVMSG", "NOTICE"):
				await client.send(f":{nick}!user@client.textual.test {line}")
		return True

	if not await echo_for(8):
		return

	await client.send(f":NickServ!NickServ@{SERVICES_HOST} NOTICE {nick} :This nickname is registered. Please choose a different nickname, or identify via /msg NickServ identify <password>.")

	if not await echo_for(3):
		return

	result(len(client.sent(lambda line: line.upper().startswith("PRIVMSG NICKSERV ") and "IDENTIFY" in line.upper())) == 1, "password sent to NickServ (and echoed)")
	result(len(client.sent(lambda line: line.upper().startswith("PRIVMSG *PLAYBACK "))) >= 1, "playback requested from *playback (and echoed)")

	await client.send(f":NickServ!NickServ@{SERVICES_HOST} NOTICE {nick} :You are now identified for {nick}.")

	print("WAITING: look at the window list and the console", flush=True)
	await echo_for(600)


async def scenario_long_line(client):
	"""The server sends 70 KiB without a line break; the client must disconnect."""
	await client.collect(2)

	await client.send_raw(b"A" * (70 * 1024))

	still_connected = await client.collect(5)
	result(not still_connected, "client disconnected after 64 KiB without a line break")


async def scenario_review_crashes(client):
	"""Review fixes, group 1. Connect with Development/dev connect
	'irc://127.0.0.1:6680/%23ok,%23x%0D%0APRIVMSG%20NickServ%20:hijacked': the link's
	second channel hides a line break and must be dropped, so the client joins #ok
	and never messages NickServ. Then a WALLOPS without text (crashed the client)
	and a normal one, which must show in the console."""
	await client.collect(4)

	result(len(client.sent(lambda line: "NICKSERV" in line.upper())) == 0, "no line from the link's hidden command")
	result(len(client.sent(lambda line: line.upper().startswith("JOIN") and "#OK" in line.upper())) >= 1, "joined #ok from the link")

	await client.send(":irc.textual.test WALLOPS")
	await client.send(":irc.textual.test WALLOPS :A normal WALLOPS after the empty one")

	still_connected = await client.collect(4)
	result(still_connected, "client still connected after a WALLOPS without text")

	while await client.collect(3600):
		pass


async def scenario_review_limits(client):
	"""Full-review fixes: what a hostile server can send. Offers batch and
	draft/multiline. In #limits alice sends a multi-line message of 3,000
	lines of 100 characters (300,000 in all; it crashed the client while
	being archived), then a BATCH nested 20 deep with one line inside. The
	client must stay connected after each. Stays connected."""
	if not await client.register_with_capabilities("batch message-tags server-time draft/multiline=max-bytes=4096,max-lines=100"):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #limits")
	await client.send(f":{SERVER} 353 {me} = #limits :{me} @alice")
	await client.send(f":{SERVER} 366 {me} #limits :End of /NAMES list.")
	await client.collect(2)

	lines = [":alice!a@alice.test BATCH +big draft/multiline #limits"]
	lines += [f"@batch=big :alice!a@alice.test PRIVMSG #limits :{index:04d} " + ("x" * 95) for index in range(3000)]
	lines += [":alice!a@alice.test BATCH -big"]
	log(">>", f"<multi-line batch of {len(lines) - 2} lines>")
	client.writer.write(("\r\n".join(lines) + "\r\n").encode())
	await client.writer.drain()

	await client.collect(3)
	result(await client.is_alive("big"), "client alive after a 300,000-character multi-line message")

	depth = 20
	for level in range(depth):
		parent = f"@batch=n{level - 1} " if level > 0 else ""
		await client.send(f"{parent}:{SERVER} BATCH +n{level} example.com/nested")
	await client.send(f"@batch=n{depth - 1} :alice!a@alice.test PRIVMSG #limits :Inside a batch nested {depth} deep")
	for level in reversed(range(depth)):
		await client.send(f":{SERVER} BATCH -n{level}")

	await client.collect(3)
	result(await client.is_alive("nested"), "client alive after BATCH nested 20 deep")

	# A run of 60,000 special characters: every pair was a nickname candidate
	started = time.monotonic()
	await client.send(":alice!a@alice.test PRIVMSG #limits :" + ("-" * 60000))
	alive = await client.is_alive("dashes")
	result(alive and (time.monotonic() - started) < 5, f"client answered within 5 s after 60,000 dashes ({time.monotonic() - started:.1f} s)")

	# A batch of 25,000 lines: past 20,000 they are shown as they arrive
	lines = [f":{SERVER} BATCH +long example.com/long"]
	lines += [f"@batch=long :alice!a@alice.test PRIVMSG #limits :batch line {index}" for index in range(25000)]
	lines += [f":{SERVER} BATCH -long"]
	log(">>", f"<batch of {len(lines) - 2} lines>")
	client.writer.write(("\r\n".join(lines) + "\r\n").encode())
	await client.writer.drain()

	await client.collect(5)
	result(await client.is_alive("long"), "client alive after a batch of 25,000 lines")

	while await client.collect(3600):
		pass


async def scenario_review_voice(client):
	"""In #voice you have only +v, alice has +o: right-click your own nickname,
	Take Voice must be enabled (Give Voice for alice stays greyed). A MODE
	from you is applied as the server would allow it."""
	if not await client.register_with_capabilities("multi-prefix"):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #voice")
	await client.send(f":{SERVER} 353 {me} = #voice :+{me} @alice")
	await client.send(f":{SERVER} 366 {me} #voice :End of /NAMES list.")

	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			if command.upper() == "MODE" and rest.startswith("#voice "):
				await client.send(f":{me}!user@client.textual.test MODE {rest}")
				result(True, f"MODE sent: {rest}")
		seen = len(client.received)


async def scenario_review_replies(client):
	"""Replies and reactions to you. In #mine (message-tags, echo-message)
	the client's own line from another device (msgid m1), alice's question
	(a1), then alice replies to m1 without naming anyone (must highlight)
	and bob replies to a1 (must not). Every PRIVMSG the client sends is
	echoed with a new msgid. "go" waits 8 s (time to put another app in
	front), then alice 👍 and bob ❤️ react to m1 (one notification, replaced),
	carol 🎉 reacts to a1 (none), and erin replies to m1 (a highlight)."""
	if not await client.register_with_capabilities("message-tags echo-message server-time batch"):
		return

	import re
	run = format(int(time.time()) % 0xfffff, "x")

	def unique(line):
		return re.sub(r"(msgid|\+reply)=([A-Za-z0-9]+)", lambda m: f"{m.group(1)}={m.group(2)}.{run}", line)

	plain_send = client.send

	async def send(line, raw=None):
		await plain_send(unique(line))

	client.send = send

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #mine")
	await client.send(f":{SERVER} 353 {me} = #mine :{me} alice bob carol erin")
	await client.send(f":{SERVER} 366 {me} #mine :End of /NAMES list.")
	await client.send(f"@msgid=m1 :{me}!user@client.textual.test PRIVMSG #mine :I pushed the fix for the reconnect loop")
	await client.send("@msgid=a1 :alice!a@alice.test PRIVMSG #mine :Does anyone know when the beta ships?")
	await client.send("@msgid=a2;+reply=m1 :alice!a@alice.test PRIVMSG #mine :yes, works here")
	await client.send("@msgid=b1;+reply=a1 :bob!b@bob.test PRIVMSG #mine :next week, I think")

	seen = 0
	echoed = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			tags = ""
			rest_of_line = line
			if line.startswith("@"):
				tags, _, rest_of_line = line[1:].partition(" ")
			command, _, rest = rest_of_line.partition(" ")
			if command.upper() not in ("PRIVMSG", "NOTICE", "TAGMSG"):
				continue
			client_tags = [tag for tag in tags.split(";") if tag.startswith("+")]
			echoed += 1
			echo_tags = ";".join([f"msgid=me{echoed}.{run}"] + client_tags)
			await plain_send(f"@{echo_tags} :{me}!user@client.textual.test {command.upper()} {rest}")
			if command.upper() == "PRIVMSG" and rest.endswith(" :go"):
				log("··", "reactions and a reply in 8 s")
				await asyncio.sleep(8)
				await client.send("@+draft/react=👍;+reply=m1 :alice!a@alice.test TAGMSG #mine")
				await asyncio.sleep(3)
				await client.send("@+draft/react=❤️;+reply=m1 :bob!b@bob.test TAGMSG #mine")
				await client.send("@+draft/react=🎉;+reply=a1 :carol!c@carol.test TAGMSG #mine")
				await asyncio.sleep(3)
				await client.send("@msgid=e1;+reply=m1 :erin!r@erin.test PRIVMSG #mine :nice, thanks")
				log("··", "sent")
		seen = len(client.received)


async def scenario_review_match(client):
	"""Each highlight word's own match type. Joins #words (alice, bob,
	carol). "go" there: 5 s later bob says a bug (whole word: highlight),
	debugging (no), textualapp (part of a word: highlight), v8.0
	(regular expression: highlight) and the client's nickname (highlight
	with regular-expression words around); alice says hello (every message
	from alice: highlight); carol says nothing much (no highlight)."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #words")
	await client.send(f":{SERVER} 353 {me} = #words :{me} alice bob carol")
	await client.send(f":{SERVER} 366 {me} #words :End of /NAMES list.")

	round = 0
	seen = 0

	while await client.collect(1):
		said = [line for line in client.received[seen:] if line.upper().startswith("PRIVMSG ") and line.endswith(" :go")]
		seen = len(client.received)

		if not said:
			continue

		if not await client.collect(5):
			return

		seen = len(client.received)
		round += 1

		await client.send(f":bob!b@bob.test PRIVMSG #words :{round}: found a bug in the parser (highlight)")
		await client.send(f":bob!b@bob.test PRIVMSG #words :{round}: debugging the parser (no highlight)")
		await client.send(f":bob!b@bob.test PRIVMSG #words :{round}: textualapp is up again (highlight)")
		await client.send(f":bob!b@bob.test PRIVMSG #words :{round}: out in v8.0 today (highlight)")
		await client.send(f":bob!b@bob.test PRIVMSG #words :{round}: {me}, are you there? (highlight)")
		await client.send(f":alice!a@alice.test PRIVMSG #words :{round}: just saying hello (highlight)")
		await client.send(f":carol!c@carol.test PRIVMSG #words :{round}: nothing much here (no highlight)")


async def scenario_review_filters(client):
	"""Chat Filter: several filters per line and capture groups. Joins
	#filters (alice, bob). "go" there: 5 s later bob says "deployed v8.0 to
	prod" and alice says "lunch?". A first filter matching "deployed (\\S+)
	to (\\S+)" with "Keep checking" on and the command "/msg #filters
	%_match_1_% is on %_match_2_%", and a second matching "deployed" that
	hides the line: the line goes and "v8.0 is on prod" is sent (logged here).
	With "Keep checking" off the line stays."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #filters")
	await client.send(f":{SERVER} 353 {me} = #filters :{me} alice bob")
	await client.send(f":{SERVER} 366 {me} #filters :End of /NAMES list.")

	round = 0
	seen = 0

	while await client.collect(1):
		new_lines = client.received[seen:]
		seen = len(client.received)

		for line in new_lines:
			if line.upper().startswith("PRIVMSG ") and not line.endswith(" :go"):
				log("··", f"client said: {line}")

		if not [line for line in new_lines if line.upper().startswith("PRIVMSG ") and line.endswith(" :go")]:
			continue

		if not await client.collect(5):
			return

		for line in client.received[seen:]:
			if line.upper().startswith("PRIVMSG "):
				log("··", f"client said: {line}")

		seen = len(client.received)
		round += 1

		await client.send(f":bob!b@bob.test PRIVMSG #filters :{round}: deployed v8.0 to prod")
		await client.send(f":alice!a@alice.test PRIVMSG #filters :{round}: lunch?")


async def scenario_review_eventshow(client):
	"""A channel's Show or Combine against events hidden in Settings: #show
	and #plain, both with bob, carol and dave (away-notify on). "go" in
	either: 5 s later erin and frank join both, bob leaves both, carol quits,
	dave goes away, and a message in each. With joins, leaves, quits and away
	hidden in Settings and #show set to Show (or Combine): #show lists the
	joins, the leave and the quit, never the away; #plain shows none of them."""
	if not await client.register_with_capabilities("server-time away-notify"):
		return

	me = client.nickname
	channels = ("#show", "#plain")

	for channel in channels:
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{me} bob carol dave")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	round = 0
	seen = 0

	while await client.collect(1):
		said = [line for line in client.received[seen:] if line.upper().startswith("PRIVMSG ") and line.endswith(" :go")]
		seen = len(client.received)

		if not said:
			continue

		if not await client.collect(5):
			return

		seen = len(client.received)
		round += 1

		for channel in channels:
			await client.send(f":erin{round}!e@erin.test JOIN {channel}")
			await client.send(f":frank{round}!f@frank.test JOIN {channel}")

		for channel in channels:
			await client.send(f":bob!b@bob.test PART {channel} :later")

		await client.send(":carol!c@carol.test QUIT :gone")
		await client.send(":dave!d@dave.test AWAY :lunch")

		for channel in channels:
			await client.send(f":dave!d@dave.test PRIVMSG {channel} :{round}: message in {channel}")

		# Back for the next round
		for channel in channels:
			await client.send(f":bob!b@bob.test JOIN {channel}")
			await client.send(f":carol!c@carol.test JOIN {channel}")

		await client.send(":dave!d@dave.test AWAY")


async def scenario_review_ignorechan(client):
	"""An ignore limited to a channel: #a and #b, both with alice and bob.
	"go" anywhere: 5 s later bob speaks in #a and #b and to the client
	privately, leaves and rejoins both, quits and joins both again; alice
	speaks in #a. Ignore bob in #a only: in #a only alice's line shows, in
	#b everything of bob's, and his private message arrives."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname
	channels = ("#a", "#b")

	for channel in channels:
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{me} alice bob")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	round = 0
	seen = 0

	while await client.collect(1):
		said = [line for line in client.received[seen:] if line.upper().startswith("PRIVMSG ") and line.endswith(" :go")]
		seen = len(client.received)

		if not said:
			continue

		if not await client.collect(5):
			return

		seen = len(client.received)
		round += 1

		bob = ":bob!b@bob.example"

		for channel in channels:
			await client.send(f"{bob} PRIVMSG {channel} :{round}: bob in {channel}")

		await client.send(f"{bob} PRIVMSG {me} :{round}: bob privately")

		for channel in channels:
			await client.send(f"{bob} PART {channel} :brb")
			await client.send(f"{bob} JOIN {channel}")

		await client.send(f"{bob} QUIT :gone")

		for channel in channels:
			await client.send(f"{bob} JOIN {channel}")

		await client.send(f":alice!a@alice.example PRIVMSG #a :{round}: alice in #a")


async def scenario_review_kick(client):
	"""Kick and ban with a reason and a duration, and Quiet. The client is
	operator in #ops; bob, carol, dave and erin join (with addresses). Every
	KICK and MODE the client sends is logged and echoed, so it shows. "back"
	in #ops brings the kicked people back."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname
	people = ("bob", "carol", "dave", "erin")
	kicked = set()

	await client.send(f":{me}!user@client.textual.test JOIN #ops")
	await client.send(f":{SERVER} 353 {me} = #ops :@{me}")
	await client.send(f":{SERVER} 366 {me} #ops :End of /NAMES list.")

	for nickname in people:
		await client.send(f":{nickname}!{nickname[0]}@{nickname}.example JOIN #ops")

	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			command = command.upper()

			if command == "KICK":
				channel, _, rest = rest.partition(" ")
				nickname, _, reason = rest.partition(" ")
				reason = reason[1:] if reason.startswith(":") else reason
				log("··", f"KICK {nickname} from {channel}, reason: {reason}")
				await client.send(f":{me}!user@client.textual.test KICK {channel} {nickname} :{reason}")
				kicked.add(nickname)
			elif command == "MODE" and rest.startswith("#ops "):
				log("··", f"MODE {rest}")
				await client.send(f":{me}!user@client.textual.test MODE {rest}")
			elif command == "PRIVMSG" and rest.endswith(" :back"):
				for nickname in sorted(kicked):
					await client.send(f":{nickname}!{nickname[0]}@{nickname}.example JOIN #ops")
				kicked.clear()

		seen = len(client.received)


async def run_review_quietext(client, inspircd):
	"""Quiets as bans with an extban, where +q is the owner status. The
	server is UnrealIRCd-like (EXTBAN=~,…q…: ~q:, listed as ~quiet:) or
	InspIRCd-like (EXTBAN=,…m…: m:). The client owns #mod with bob and carol
	(with addresses). The ban list starts with a plain ban and a quiet; MODE
	+b/-b from the client changes it (logged, echoed); MODE #mod b lists it."""
	if inspircd:
		client.isupport_extra = "PREFIX=(qaohv)~&@%+ EXTBAN=,ABCDMNOQRSTUacjmnprsuw"
		quiet, listed = "m:", "m:"
	else:
		client.isupport_extra = "PREFIX=(qaohv)~&@%+ EXTBAN=~,acfjmnpqrtCGOST"
		quiet, listed = "~q:", "~quiet:"

	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	bans = [("*!*@old.example", "alice!a@alice.example"), (f"{listed}*!*@noisy.example", "alice!a@alice.example")]

	await client.send(f":{me}!user@client.textual.test JOIN #mod")
	await client.send(f":{SERVER} 353 {me} = #mod :~{me}")
	await client.send(f":{SERVER} 366 {me} #mod :End of /NAMES list.")

	for nickname in ("bob", "carol"):
		await client.send(f":{nickname}!{nickname[0]}@{nickname}.example JOIN #mod")

	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")

			if command.upper() != "MODE" or not rest.startswith("#mod"):
				continue

			parts = rest.split(" ")

			if len(parts) == 2 and parts[1] in ("b", "+b"):
				for mask, setter in bans:
					await client.send(f":{SERVER} 367 {me} #mod {mask} {setter} 1700000000")
				await client.send(f":{SERVER} 368 {me} #mod :End of Channel Ban List")
				log("··", f"listed {len(bans)} bans")
				continue

			if len(parts) >= 3 and parts[1] in ("+b", "-b"):
				for mask in parts[2:]:
					shown = mask
					if mask.lower().startswith(quiet) and listed != quiet:
						shown = listed + mask[len(quiet):]
					if parts[1] == "+b":
						bans.append((shown, f"{me}!user@client.textual.test"))
					else:
						bans = [ban for ban in bans if ban[0].lower() not in (mask.lower(), shown.lower())]
					log("··", f"MODE #mod {parts[1]} {mask}")
					await client.send(f":{me}!user@client.textual.test MODE #mod {parts[1]} {mask}")

		seen = len(client.received)


async def scenario_review_quietext(client):
	await run_review_quietext(client, inspircd=False)


async def scenario_review_quietext_insp(client):
	await run_review_quietext(client, inspircd=True)


async def scenario_review_important(client):
	"""Next Important Channel. Joins #a, #b, #c and #home. "go" in #home: 5 s
	later carol chats in #a, erin in #b, dave mentions the client in #c and
	bob writes privately. From #home, ⌘J goes to #c (the mention), then bob
	(the private message), then #a and #b (unread)."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	for channel in ("#a", "#b", "#c", "#home"):
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{me} bob carol dave erin")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	round = 0
	seen = 0

	while await client.collect(1):
		said = [line for line in client.received[seen:] if line.upper().startswith("PRIVMSG ") and line.endswith(" :go")]
		seen = len(client.received)

		if not said:
			continue

		if not await client.collect(5):
			return

		seen = len(client.received)
		round += 1

		await client.send(f":carol!c@carol.example PRIVMSG #a :{round}: just chatting in #a")
		await client.send(f":erin!e@erin.example PRIVMSG #b :{round}: just chatting in #b")
		await client.send(f":dave!d@dave.example PRIVMSG #c :{round}: {me}, can you look at this?")
		await client.send(f":bob!b@bob.example PRIVMSG {me} :{round}: a private question")


async def scenario_review_translate(client):
	"""Translate: #world with a German line from hans (with a message ID) and
	a French one from marie (without), already there when the client joins."""
	if not await client.register_with_capabilities("server-time message-tags"):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #world")
	await client.send(f":{SERVER} 353 {me} = #world :{me} hans marie")
	await client.send(f":{SERVER} 366 {me} #world :End of /NAMES list.")
	await client.send("@msgid=de1 :hans!h@hans.example PRIVMSG #world :Guten Morgen! Das neue Update ist heute Abend fertig.")
	await client.send(":marie!m@marie.example PRIVMSG #world :Bonjour à tous, quelqu'un a testé la nouvelle version ?")

	while await client.collect(1):
		pass


async def scenario_review_readmarker(client):
	"""Read markers (draft/read-marker). The client joins #lobby, then #read.
	"go" in #lobby: eight messages in #read (server-time, the fourth names
	the client), then 6 s later another client's marker up to the fifth:
	#read must drop from 8 to 3 unread, the mention gone. "more" adds three
	messages to #read. "notify": 8 s later three mentions in #read (each a
	notification); "mark2" and "mark3" then send another client's marker up
	to the second and the third: Notification Center must go from 3 to 1 to
	none. Every MARKREAD the
	client sends is logged and echoed back, as servers do; Mark All as
	Read must send one for #read."""
	if not await client.register_with_capabilities("draft/read-marker server-time message-tags"):
		return

	import datetime

	def stamp(moment):
		return "time=" + moment.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (moment.microsecond // 1000)

	me = client.nickname

	for channel in ("#lobby", "#read"):
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{me} alice bob")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")
		await client.send(f":{SERVER} MARKREAD {channel} timestamp=*")

	await client.send(f"@{stamp(datetime.datetime.now(datetime.timezone.utc))} :alice!a@alice.test PRIVMSG #lobby :say go here, then watch #read")

	seen = 0
	mention_times = []

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			if command.upper() == "MARKREAD":
				log("··", f"client: {line}")
				target, _, value = rest.partition(" ")
				await client.send(f":{SERVER} MARKREAD {target} {value or 'timestamp=*'}")
				continue
			if command.upper() != "PRIVMSG":
				continue
			now = datetime.datetime.now(datetime.timezone.utc)
			if rest.endswith(" :go"):
				times = [now + datetime.timedelta(milliseconds=100 * n) for n in range(8)]
				for n, moment in enumerate(times, start=1):
					text = f"{me}: message {n}, this one is for you" if n == 4 else f"message {n}"
					sender = "alice" if n % 2 else "bob"
					await client.send(f"@{stamp(moment)} :{sender}!x@{sender}.test PRIVMSG #read :{text}")
				log("··", "8 messages in #read; the marker up to the fifth in 6 s")
				await asyncio.sleep(6)
				await client.send(f":{SERVER} MARKREAD #read {stamp(times[4]).replace('time=', 'timestamp=')}")
				log("··", f"sent MARKREAD #read up to message 5")
			elif rest.endswith(" :more"):
				for n in range(3):
					moment = now + datetime.timedelta(milliseconds=100 * n)
					await client.send(f"@{stamp(moment)} :alice!a@alice.test PRIVMSG #read :later message {n + 1}")
			elif rest.endswith(" :notify"):
				log("··", "three mentions in #read in 8 s")
				await asyncio.sleep(8)
				mention_times = []
				for n in range(1, 4):
					moment = datetime.datetime.now(datetime.timezone.utc)
					mention_times.append(moment)
					await client.send(f"@{stamp(moment)} :alice!a@alice.test PRIVMSG #read :{me}: mention {n}")
					await asyncio.sleep(1)
			elif rest.endswith(" :mark2") or rest.endswith(" :mark3"):
				n = int(rest[-1])
				await client.send(f":{SERVER} MARKREAD #read {stamp(mention_times[n - 1]).replace('time=', 'timestamp=')}")
				log("··", f"sent MARKREAD #read up to mention {n}")
		seen = len(client.received)


async def scenario_review_notifyme(client):
	"""Server "Notify me". The client joins #lobby and #busy. "go" in #lobby:
	8 s later (time to put another app in front) bob says a plain line in
	#busy, alice mentions the client in #busy and carol sends a private
	message. With Settings › Notifications › Channel Message on and the
	server set to "Only highlights", the mention and carol notify, bob's
	line doesn't."""
	if not await client.register_with_capabilities("server-time message-tags"):
		return

	me = client.nickname

	for channel in ("#lobby", "#busy"):
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{me} alice bob")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			if command.upper() == "PRIVMSG" and rest.endswith(" :go"):
				log("··", "three messages in 8 s")
				await asyncio.sleep(8)
				await client.send(":bob!b@bob.test PRIVMSG #busy :a plain line about lunch")
				await asyncio.sleep(1)
				await client.send(f":alice!a@alice.test PRIVMSG #busy :{me}: can you review this?")
				await asyncio.sleep(1)
				await client.send(f":carol!c@carol.test PRIVMSG {me} :hi, a private message")
				log("··", "sent")
		seen = len(client.received)


async def scenario_review_monitor(client):
	"""Private message partners on MONITOR (MONITOR=2). alice, bob and carol
	write to the client, which opens three queries: alice and bob must be
	added to MONITOR (the limit), carol asked about by ISON. "off" in #lobby:
	alice goes offline (731), her topic bar must say "Offline"; "on": she is
	back (730). Closing a query must send MONITOR -. MONITOR and ISON lines
	are logged."""
	client.isupport_extra = "MONITOR=2"
	if not await client.register_with_capabilities("server-time message-tags"):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #lobby")
	await client.send(f":{SERVER} 353 {me} = #lobby :{me} dave")
	await client.send(f":{SERVER} 366 {me} #lobby :End of /NAMES list.")
	await client.send(f":dave!d@dave.test PRIVMSG #lobby :say off or on here")

	for nickname in ("alice", "bob", "carol"):
		await client.send(f":{nickname}!x@{nickname}.test PRIVMSG {me} :hi, this is {nickname}")

	online = {"alice", "bob", "carol"}
	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			command = command.upper()
			if command == "MONITOR":
				log("··", f"client: {line}")
				parts = rest.split(" ", 1)
				if parts[0] == "+" and len(parts) > 1:
					names = parts[1].lstrip(":").split(",")
					on = [n for n in names if n.lower() in online]
					off = [n for n in names if n.lower() not in online]
					if on:
						await client.send(f":{SERVER} 730 {me} :" + ",".join(f"{n}!x@{n.lower()}.test" for n in on))
					if off:
						await client.send(f":{SERVER} 731 {me} :" + ",".join(off))
			elif command == "ISON":
				log("··", f"client: {line}")
				names = rest.lstrip(":").split(" ")
				await client.send(f":{SERVER} 303 {me} :" + " ".join(n for n in names if n.lower() in online))
			elif command == "PRIVMSG" and rest.endswith(" :off"):
				online.discard("alice")
				await client.send(f":{SERVER} 731 {me} :alice")
				log("··", "alice is offline")
			elif command == "PRIVMSG" and rest.endswith(" :on"):
				online.add("alice")
				await client.send(f":{SERVER} 730 {me} :alice!x@alice.test")
				log("··", "alice is back")
		seen = len(client.received)


async def run_review_regain(client, monitor):
	"""The client's nickname is taken at registration (433), so it logs in
	under an alternate. "free" in #lobby frees it: with MONITOR the server
	sends 731 (and answers MONITOR + with 730 or 731), without it ISON leaves
	it out. The client must then send NICK for its configured nickname, unless
	it changed nickname by hand first. NICK, MONITOR and ISON are logged."""
	if monitor:
		client.isupport_extra = "MONITOR=100"

	wanted = None
	alternate = False
	cap_ended = False
	seen_commands = set()

	while True:
		line = await client.read_line()
		if line is None:
			return
		command, _, rest = line.partition(" ")
		command = command.upper()
		seen_commands.add(command)
		if command == "CAP" and rest.upper().startswith("LS"):
			await client.send(f":{SERVER} CAP * LS :server-time")
		elif command == "CAP" and rest.upper().startswith("REQ"):
			await client.send(f":{SERVER} CAP * ACK :{rest.split(' ', 1)[1].lstrip(':')}")
		elif command == "NICK":
			nickname = rest.lstrip(":")
			if wanted is None:
				wanted = nickname
				log("··", f"{nickname} is taken")
				await client.send(f":{SERVER} 433 * {nickname} :Nickname is already in use")
			else:
				client.nickname = nickname
				alternate = True
		elif command == "CAP" and rest.upper().startswith("END"):
			cap_ended = True
		if alternate and cap_ended and "USER" in seen_commands:
			break

	await client.welcome()

	me = client.nickname
	taken = True

	await client.send(f":{me}!user@client.textual.test JOIN #lobby")
	await client.send(f":{SERVER} 353 {me} = #lobby :{me} dave")
	await client.send(f":{SERVER} 366 {me} #lobby :End of /NAMES list.")
	await client.send(f":dave!d@dave.test PRIVMSG #lobby :{wanted} is taken; say free here to free it")

	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			command = command.upper()
			if command in ("MONITOR", "ISON", "NICK"):
				log("··", f"client: {line}")
			if command == "NICK":
				new = rest.lstrip(":")
				if new.lower() == wanted.lower() and taken:
					await client.send(f":{SERVER} 433 {me} {new} :Nickname is already in use")
					continue
				await client.send(f":{me}!user@client.textual.test NICK :{new}")
				me = new
			elif command == "MONITOR":
				parts = rest.split(" ", 1)
				if parts[0] == "+" and len(parts) > 1:
					for name in parts[1].lstrip(":").split(","):
						if name.lower() == wanted.lower() and taken:
							await client.send(f":{SERVER} 730 {me} :{name}!x@elsewhere.test")
						else:
							await client.send(f":{SERVER} 731 {me} :{name}")
			elif command == "ISON":
				names = rest.lstrip(":").split(" ")
				await client.send(f":{SERVER} 303 {me} :" + " ".join(n for n in names if n.lower() == wanted.lower() and taken))
			elif command == "PRIVMSG" and rest.endswith(" :free"):
				taken = False
				log("··", f"{wanted} is free")
				if monitor:
					await client.send(f":{SERVER} 731 {me} :{wanted}")
		seen = len(client.received)


async def scenario_review_regain(client):
	"""See run_review_regain: with MONITOR."""
	await run_review_regain(client, True)


async def scenario_review_regain_ison(client):
	"""See run_review_regain: without MONITOR (ISON every 30 s)."""
	await run_review_regain(client, False)


async def scenario_review_caps(client):
	"""Offers away-notify, account-tag, chghost, message-tags and
	server-time; the log shows which the client requests (CAP REQ). With
	"away-notify message-tags" in Server Properties › Connection › Don't
	request these, those two must be missing."""
	if not await client.register_with_capabilities("away-notify account-tag chghost message-tags server-time"):
		return

	for line in client.registration_lines:
		if line.upper().startswith("CAP REQ"):
			log("··", f"client asked for: {line.split(' ', 2)[2].lstrip(':')}")

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #lobby")
	await client.send(f":{SERVER} 353 {me} = #lobby :{me} dave")
	await client.send(f":{SERVER} 366 {me} #lobby :End of /NAMES list.")

	while await client.collect(5):
		pass


async def scenario_review_typing(client):
	"""In #typing alice keeps typing (a +typing=active TAGMSG every 3 s, as
	clients repeat it), so the indicator stays up while connected: with
	"Show when others are typing" off it must go away at once and stay away."""
	if not await client.register_with_capabilities("server-time message-tags"):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #typing")
	await client.send(f":{SERVER} 353 {me} = #typing :{me} alice bob")
	await client.send(f":{SERVER} 366 {me} #typing :End of /NAMES list.")
	await client.send(":alice!a@alice.test PRIVMSG #typing :let me write something longer")

	while await client.collect(3):
		await client.send("@+typing=active :alice!a@alice.test TAGMSG #typing")


async def scenario_review_banned(client):
	"""A refused login: 8 s after NICK and USER (time to turn on auto-reconnect
	with vm-dev config), 465 and an ERROR naming a K-line, then the connection
	closes. Textual must say why and not reconnect."""
	while True:
		line = await client.read_line()
		if line is None:
			return
		if line.upper().startswith("USER"):
			break

	await asyncio.sleep(8)

	await client.send(f":{SERVER} 465 * :You are banned from this server")
	await client.send("ERROR :Closing Link: 127.0.0.1 (K-Lined)")

	result(True, "sent 465 and a K-line ERROR")


async def scenario_review_clock(client):
	"""A server clock three minutes behind (server-time on every line, the
	welcome too): alice's CTCP VERSION must be answered, not taken for
	replayed history. In #clock alice reacts to her message with a family
	emoji (joined by U+200D) and the flag of England (tag characters)."""
	import datetime

	def stamp(msgid=None):
		moment = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(seconds=180)
		tags = "time=" + moment.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (moment.microsecond // 1000)
		if msgid:
			tags += f";msgid={msgid}"
		return f"@{tags} "

	if not await client.register_with_capabilities("message-tags server-time", welcome_prefix=stamp()):
		return

	me = client.nickname

	await client.send(stamp() + f":{me}!user@client.textual.test JOIN #clock")
	await client.send(stamp() + f":{SERVER} 353 {me} = #clock :{me} alice")
	await client.send(stamp() + f":{SERVER} 366 {me} #clock :End of /NAMES list.")
	await client.collect(2)
	await client.send(stamp("k1") + ":alice!a@alice.test PRIVMSG #clock :Our server's clock is three minutes slow")
	await client.send(stamp()[:-1] + ";+draft/react=\U0001F468\u200D\U0001F469\u200D\U0001F467;+draft/reply=k1 :alice!a@alice.test TAGMSG #clock")
	await client.send(stamp()[:-1] + ";+draft/react=\U0001F3F4\U000E0067\U000E0062\U000E0065\U000E006E\U000E0067\U000E007F;+draft/reply=k1 :alice!a@alice.test TAGMSG #clock")
	await client.send(stamp() + ":alice!a@alice.test PRIVMSG " + me + " :\x01VERSION\x01")

	await client.collect(5)

	answered = client.sent(lambda line: "NOTICE alice" in line and "VERSION" in line)
	result(bool(answered), "CTCP VERSION answered with a server clock 180 s behind" if answered else "CTCP VERSION not answered (taken for history)")
	check("#clock: alice's message has a family and an England flag reaction")

	while await client.collect(5):
		pass


async def scenario_review_held_batches(client):
	"""(BATCH) Lines held in all open batches together are limited: three open
	batches hold 50,000 lines, then a CTCP VERSION in one of them must be
	answered at once instead of waiting until the batches close or flush."""
	if not await client.register_with_capabilities("batch message-tags server-time"):
		return

	me = client.nickname

	lines = []

	for token, count in (("a", 17000), ("b", 17000), ("c", 16000)):
		lines.append(f":{SERVER} BATCH +{token} example.com/held")
		lines += [f"@batch={token} :{SERVER} PONG {SERVER} :held {index}" for index in range(count)]

	log(">>", f"<three open batches holding {len(lines) - 3} lines>")
	client.writer.write(("\r\n".join(lines) + "\r\n").encode())
	await client.writer.drain()

	await client.collect(3)

	started = time.monotonic()
	await client.send(f"@batch=c :probe!p@probe.test PRIVMSG {me} :\x01VERSION\x01")

	answered = False

	while not answered and (remaining := 10 - (time.monotonic() - started)) > 0:
		count = len(client.received)

		if not await client.collect(min(remaining, 0.5)):
			break

		answered = any("NOTICE probe" in line and "VERSION" in line for line in client.received[count:])

	result(answered, f"a line past 50,000 held ones is handled at once ({time.monotonic() - started:.1f} s)")

	for token in ("a", "b", "c"):
		await client.send(f":{SERVER} BATCH -{token}")

	await client.collect(5)
	result(await client.is_alive("held"), "client alive after the batches closed")

	while await client.collect(3600):
		pass


async def scenario_review_mentions(client):
	"""Full-review fixes: Mentions keeps its place. In #mentions alice names
	you 40 times, then once every 5 seconds. Open Mentions (Control-5),
	scroll down and select a row: new ones go on top while the list stays
	where it is. Stays connected."""
	if not await client.register_with_capabilities("server-time message-tags"):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #mentions")
	await client.send(f":{SERVER} 353 {me} = #mentions :{me} alice")
	await client.send(f":{SERVER} 366 {me} #mentions :End of /NAMES list.")
	await client.collect(1)

	for index in range(40):
		await client.send(f":alice!a@alice.test PRIVMSG #mentions :{me}: mention {index + 1}")

	count = 40

	while await client.collect(5):
		count += 1
		await client.send(f":alice!a@alice.test PRIVMSG #mentions :{me}: mention {count}")


async def scenario_review_cap_flood(client):
	"""Full-review fixes: CAP LS that keeps going. Answers CAP LS with 2,000
	continuation lines of 50 capabilities each (100,000 in all), then the
	last line. The client must finish registering (it takes the list at
	1,000 and skips the rest) and stay connected. Stays connected."""
	seen = set()
	requested = []

	while True:
		line = await client.read_line()
		if line is None:
			return

		command, _, rest = line.partition(" ")
		command = command.upper()
		seen.add(command)

		if command == "CAP" and rest.upper().startswith("LS"):
			lines = []
			for block in range(2000):
				capabilities = " ".join(f"example.com/cap{block}-{index}" for index in range(50))
				lines.append(f":{SERVER} CAP * LS * :{capabilities}")
			lines.append(f":{SERVER} CAP * LS :message-tags server-time")
			log(">>", f"<CAP LS of {len(lines)} lines>")
			client.writer.write(("\r\n".join(lines) + "\r\n").encode())
			await client.writer.drain()
		elif command == "CAP" and rest.upper().startswith("REQ"):
			capabilities = rest.split(" ", 1)[1].lstrip(":")
			requested.append(capabilities)
			await client.send(f":{SERVER} CAP * ACK :{capabilities}")
		elif command == "CAP" and rest.upper().startswith("END"):
			if "NICK" in seen and "USER" in seen:
				break
		elif command == "NICK":
			client.nickname = rest.lstrip(":")

	await client.welcome()

	result(True, f"client finished registering after a CAP LS of 100,000 capabilities ({len(requested)} REQ lines)")

	await client.collect(2)
	result(await client.is_alive("cap"), "client alive after registering")

	while await client.collect(3600):
		pass


async def scenario_review_irc(client):
	"""Review fixes, group 3. Set AutojoinChannelOnInvite to YES before starting
	Textual Dev. Registers with echo-message, server-time and message-tags. Checked
	here: invites to "0" and "#a,0" are not joined, "#invited" is. To look at: alice
	left #r's member list (QUIT without a reason), carol's line (empty time= tag)
	shows today's time, the query "bob" is now "Bob". Then type /smsg dave secret
	and /msg nick@server hi: the server echoes them and no query may open."""
	if not await client.register_with_capabilities("echo-message server-time message-tags"):
		return

	nick = client.nickname
	await client.send(f":{nick}!user@client.textual.test JOIN #r")
	await client.send(f":{SERVER} 353 {nick} = #r :@{nick} alice bob carol")
	await client.send(f":{SERVER} 366 {nick} #r :End of /NAMES list.")
	await client.collect(2)

	await client.send(":alice!a@friend.test QUIT")
	await client.send("@time= :carol!c@friend.test PRIVMSG #r :this line has an empty time tag and must show today's time")
	await client.send(f":bob!b@friend.test PRIVMSG {nick} :hi from bob, this query must become Bob")
	await client.collect(2)
	await client.send(":bob!b@friend.test NICK Bob")
	await client.send(f":Bob!b@friend.test PRIVMSG {nick} :now I am Bob")
	result(await client.is_alive("quit"), "still connected after a QUIT without a reason")

	await client.send(f":inviter!i@friend.test INVITE {nick} 0")
	await client.send(f":inviter!i@friend.test INVITE {nick} :#a,0")
	await client.send(f":inviter!i@friend.test INVITE {nick} #invited")
	await client.collect(4)

	joined = [line.split(" ")[1].lstrip(":").split(",") for line in client.received if line.upper().startswith("JOIN ")]
	result(not any("0" in targets for targets in joined), "no JOIN 0 from an invite")
	result(any("#invited" in targets for targets in joined), "an invite to #invited was joined")

	print("WAITING: type /smsg dave secret and /msg nick@server hi", flush=True)
	end = time.monotonic() + 600
	while (remaining := end - time.monotonic()) > 0:
		try:
			line = await asyncio.wait_for(client.read_line(), remaining)
		except asyncio.TimeoutError:
			break
		if line is None:
			break
		command, _, rest = line.partition(" ")
		if command.upper() == "PING":
			await client.send(f":{SERVER} PONG {SERVER} {rest}")
		elif command.upper() in ("PRIVMSG", "NOTICE"):
			await client.send(f":{nick}!user@client.textual.test {line}")


async def scenario_review_view(client):
	"""Review fixes, group 4 (import the two review filters first). The console
	must not show the 004 line ("scripted io bklov"): a filter saved with the
	numeric "4". In #v: alice's line with "&local" shows it once (not "&amp;local");
	the stranger's "spam" line (not in the member list) and alice's line of a's
	ending in b (the filter's slow pattern) are hidden; the copy line copies as
	"&lt;b&gt;"; the last line shows."""
	nick = client.nickname
	await client.send(f":{SERVER} 005 {nick} CHANTYPES=#& :are supported by this server")
	await client.send(f":{nick}!user@client.textual.test JOIN #v")
	await client.send(f":{SERVER} 353 {nick} = #v :@{nick} alice")
	await client.send(f":{SERVER} 366 {nick} #v :End of /NAMES list.")
	await client.collect(2)

	await client.send(":alice!a@friend.test PRIVMSG #v :hello, see &local and #v")
	await client.send(":stranger!s@elsewhere.test PRIVMSG #v :spam from someone outside the member list")
	await client.send(":alice!a@friend.test PRIVMSG #v :" + "a" * 40 + "b")
	await client.send(":alice!a@friend.test PRIVMSG #v :copy me: &lt;b&gt;")
	await client.send(":alice!a@friend.test PRIVMSG #v :the last line, after the hidden ones")

	while await client.collect(3600):
		pass


async def scenario_review_plugins(client):
	"""Plugins review. #p: alice sends :O and :o (Smiley Converter on: two
	different emoji) and links with a fragment straight after the host. Type
	/sysinfo there: the log shows what the client sends. Stays connected."""
	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #p")
	await client.send(f":{SERVER} 353 {me} = #p :{me} @alice")
	await client.send(f":{SERVER} 366 {me} #p :End of /NAMES list.")
	await client.collect(1)

	await client.send(":alice!a@alice.test PRIVMSG #p :wow :O")
	await client.send(":alice!a@alice.test PRIVMSG #p :hm :o")
	await client.send(":alice!a@alice.test PRIVMSG #p :See https://example.com#section and example.com#top")

	while await client.collect(3600):
		pass


async def scenario_review_input(client):
	"""Input field review. #c with alice, bob and _bob_ (a nickname Markdown could
	take apart), and #help and &help (one name, two prefixes) for the suggestion
	list. #op, where the client is op (member menu: mode items enabled; in #c
	they are disabled). The log shows what the client sends. Stays connected."""
	me = client.nickname

	await client.send(f":{SERVER} 005 {me} CHANTYPES=#& :are supported by this server")

	for channel, members in (("#c", f"{me} @alice bob _bob_"), ("#help", f"{me} alice"), ("&help", f"{me} bob"), ("#op", f"@{me} carol +dave")):
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{members}")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	while await client.collect(3600):
		pass


async def scenario_review_chat(client):
	"""Chat view review. In #c: two lines from alice (the second grouped in the Chat
	display), her /me (keeps its name), bob's reply (a quote), a black-on-black spoiler,
	black-on-yellow text, carl away and back, joins for a collapsed run, 150 people
	reacting to alice's first line (100 names are kept), and 40 lines to scroll
	through. Stays connected."""
	if not await client.register_with_capabilities("message-tags away-notify"):
		return

	me = client.nickname
	run = format(int(time.time()) % 0xfffff, "x")

	await client.send(f":{me}!user@client.textual.test JOIN #c")
	await client.send(f":{SERVER} 353 {me} = #c :{me} @alice +bob carl dave")
	await client.send(f":{SERVER} 366 {me} #c :End of /NAMES list.")
	await client.collect(2)

	await client.send(f"@msgid=a1{run} :alice!a@alice.test PRIVMSG #c :the first line of alice")
	await client.send(f"@msgid=a2{run} :alice!a@alice.test PRIVMSG #c :the second line of alice")
	await client.send(f":alice!a@alice.test PRIVMSG #c :\x01ACTION waves\x01")
	await client.send(f"@msgid=b1{run};+reply=a1{run} :bob!b@bob.test PRIVMSG #c :an answer with a quote above it")
	await client.send(":bob!b@bob.test PRIVMSG #c :spoiler: \x031,1secret words\x03 end")
	await client.send(":bob!b@bob.test PRIVMSG #c :art: \x031,8black on yellow\x03 end")
	await client.send(":carl!c@carl.test AWAY :lunch")
	await client.send(":carl!c@carl.test AWAY")

	for number in range(4):
		await client.send(f":joiner{number}!j@joiner.test JOIN #c")

	await client.collect(1)

	for number in range(150):
		await client.send(f"@+draft/react=👍;+reply=a1{run} :fan{number}!f@fan.test TAGMSG #c")

	await client.collect(1)

	for number in range(40):
		await client.send(f":dave!d@dave.test PRIVMSG #c :filler line {number}")

	while await client.collect(3600):
		pass


async def scenario_ctcp_flood(client):
	"""20 CTCP VERSION queries from one host and one to a channel: at most 2 replies
	to that host, none to the channel, and another host still gets an answer."""
	await client.send(f":{client.nickname}!user@client.textual.test JOIN #flood")
	await client.collect(2)

	await client.send(":flooder!f@flood.test PRIVMSG #flood :\x01VERSION\x01")
	await client.collect(1)

	channel_replies = client.sent(lambda line: line.upper().startswith("NOTICE FLOODER ") and "\x01" in line)
	result(len(channel_replies) == 0, "no reply to a CTCP query sent to a channel")

	for _ in range(20):
		await client.send(f":flooder!f@flood.test PRIVMSG {client.nickname} :\x01VERSION\x01")

	# Replies pass through the client's own flood control, so wait for stragglers
	await client.collect(15)

	replies = client.sent(lambda line: line.upper().startswith("NOTICE FLOODER ") and "\x01" in line)
	result(len(replies) <= 2, f"{len(replies)} of 20 private CTCP queries from one host answered (limit 2 per host per 10 seconds)")

	await client.send(f":friend!f@friend.test PRIVMSG {client.nickname} :\x01VERSION\x01")
	await client.collect(5)

	result(len(client.sent(lambda line: line.upper().startswith("NOTICE FRIEND ") and "\x01" in line)) == 1, "another host still gets an answer")


async def scenario_malformed(client):
	"""Malformed PREFIX values, lines without a prefix, and messages whose channel name
	contains a no-break space or a tab. The client must stay connected, and #real must
	show only the legitimate message."""
	await client.collect(1)

	for value in ["(ov", "ov)@+", ")(ov@+", "(ov)@"]:
		await client.send(f":{SERVER} 005 {client.nickname} PREFIX={value} :are supported by this server")

	result(await client.is_alive("prefix"), "connected after malformed PREFIX values")

	await client.send(f"NOTICE {client.nickname} :Notice without a prefix")
	await client.send(f"PRIVMSG {client.nickname} :Message without a prefix")

	result(await client.is_alive("no-prefix"), "connected after lines without a prefix")

	await client.send(f":{client.nickname}!user@client.textual.test JOIN #real")
	await client.collect(1)

	await client.send(":friend!f@friend.test PRIVMSG #real :legit message")
	await client.send(":spoof!s@spoof.test PRIVMSG #real\u00a0x :SPOOFED via no-break space")
	await client.send(":spoof!s@spoof.test PRIVMSG #real\tx :SPOOFED via tab")

	result(await client.is_alive("spoof"), "connected after channel names with a no-break space or tab")
	print("CHECK: #real shows 'legit message' and no SPOOFED line", flush=True)


async def wait_for_client_line(client, text, seconds=120):
	"""Until the client sends a line with this text; nothing else is answered but PING."""
	end = time.monotonic() + seconds

	while (remaining := end - time.monotonic()) > 0:
		try:
			line = await asyncio.wait_for(client.read_line(), remaining)
		except asyncio.TimeoutError:
			break

		if line is None:
			return None

		client.received.append(line)

		if line.upper().startswith("PING"):
			await client.send(f":{SERVER} PONG {SERVER} {line.partition(' ')[2]}")
		elif text in line:
			return line

	return None


async def scenario_review_receive(client):
	"""Review fixes for incoming lines. An old CTCP from history gets no answer and a
	live one does. A ChanServ notice for #r from outside it stays out of #r; one from
	a member of #member goes there. bob's query survives NICK #secret and NICK with
	no name. Away "*" reads as no reason. Then run, in order: /join #banned (refused:
	the state bar offers Join), /msg NickServ IDENTIFY hunter2 (refused: dots, no
	Resend), /msg NickServ REGAIN me hunter2 (dots), /query foo{ (renamed to bar by
	foo[ under rfc1459). Finally 130 new nicknames message the client: 100 queries
	open, the rest go to the console with one note."""
	client.isupport_extra = "CASEMAPPING=rfc1459"

	if not await client.register_with_capabilities("echo-message server-time message-tags draft/pre-away"):
		return

	nick = client.nickname

	await client.send(f":{nick}!user@client.textual.test JOIN #r")
	await client.send(f":{SERVER} 353 {nick} = #r :@{nick} bob")
	await client.send(f":{SERVER} 366 {nick} #r :End of /NAMES list.")
	await client.send(f":{nick}!user@client.textual.test JOIN #member")
	await client.send(f":{SERVER} 353 {nick} = #member :@{nick} ChanServ")
	await client.send(f":{SERVER} 366 {nick} #member :End of /NAMES list.")
	await client.collect(2)

	await client.send(f"@time=2020-01-01T00:00:00.000Z :oldcaller!o@old.test PRIVMSG {nick} :\x01VERSION\x01")
	await client.send(f":livecaller!l@live.test PRIVMSG {nick} :\x01VERSION\x01")
	await client.collect(3)
	result(len(client.sent(lambda line: line.upper().startswith("NOTICE OLDCALLER "))) == 0, "a CTCP from history gets no answer")
	result(len(client.sent(lambda line: line.upper().startswith("NOTICE LIVECALLER "))) == 1, "a live CTCP is answered")

	await client.send(f":ChanServ!x@evil.test NOTICE {nick} :[#r] spoofed-entry-line")
	await client.send(f":ChanServ!cs@member.test NOTICE {nick} :[#member] real-entry-line")
	await client.send(f":bob!b@friend.test PRIVMSG {nick} :hello-from-bob")
	await client.collect(2)
	await client.send(":bob!b@friend.test NICK #secret")
	await client.send(":bob!b@friend.test NICK :")
	await client.send(f":{SERVER} 301 {nick} unknowncarol :*")
	result(await client.is_alive("nick"), "still connected after NICK #secret and an empty NICK")

	print("WAITING: /join #banned", flush=True)
	if await wait_for_client_line(client, "JOIN #banned"):
		await client.send(f":{SERVER} 474 {nick} #banned :Cannot join channel (+b)")
	await client.collect(2)

	print("WAITING: /msg NickServ IDENTIFY hunter2", flush=True)
	if await wait_for_client_line(client, "IDENTIFY hunter2"):
		await client.send(f":{SERVER} 401 {nick} NickServ :No such nick/channel")
	await client.collect(2)

	print("WAITING: /msg NickServ REGAIN me hunter2", flush=True)
	if await wait_for_client_line(client, "REGAIN me hunter2"):
		await client.send(f":{nick}!user@client.textual.test PRIVMSG NickServ :REGAIN me hunter2")
	await client.collect(8)

	await client.send(":foo[!f@friend.test NICK bar")
	await client.collect(2)

	await client.send(f":{nick}!user@client.textual.test QUIT :self-quit-line")
	await client.collect(2)

	print("FLOOD", flush=True)
	for index in range(130):
		await client.send(f":flooder{index:03d}!f@flood.test PRIVMSG {nick} :flood-line-{index:03d}")
	await client.collect(600)


async def scenario_review_connection(client):
	"""Review fixes for the connection. draft/multiline offered twice and SERVER-TIME
	in capitals: SERVER-TIME isn't requested, as capability names are case-sensitive.
	Then 30,000 lines arrive at once in #burst and the client must still answer a PING
	and show the last line. Finally run /setname New Name: SETNAME goes out although
	the capability wasn't offered."""
	if not await client.register_with_capabilities("draft/multiline=max-bytes=4096 draft/multiline=max-bytes=2048 SERVER-TIME batch message-tags"):
		return

	requests = [line for line in client.registration_lines if line.upper().startswith("CAP REQ")]
	result(any("draft/multiline" in line for line in requests), "draft/multiline offered twice is requested once")
	result(not any("SERVER-TIME" in line for line in requests), "SERVER-TIME is not treated as server-time")

	nick = client.nickname

	await client.send(f":{nick}!user@client.textual.test JOIN #burst")
	await client.send(f":{SERVER} 353 {nick} = #burst :@{nick}")
	await client.send(f":{SERVER} 366 {nick} #burst :End of /NAMES list.")
	await client.collect(2)

	client.writer.write("".join(f":burster!b@burst.test PRIVMSG #burst :burst-line-{index:05d}\r\n" for index in range(30000)).encode())
	await client.writer.drain()
	print("BURST SENT", flush=True)
	await client.collect(20)
	result(await client.is_alive("burst"), "still answers a PING after 30,000 lines")

	while await client.collect(3600):
		pass


async def scenario_review_dcc(client):
	"""Review fixes for DCC offers, with "Download it" on and without
	-TextualDevAllowLocalFileOffers. An offer naming this Mac waits for a click,
	so nothing connects. 12 different offers from one person: 10 are kept, 2 are
	refused in the console. A repeat of a kept offer is dropped without a line."""
	await client.collect(1)

	connections = []

	async def on_connect(reader, writer):
		connections.append(True)
		writer.close()

	server = await asyncio.start_server(on_connect, "127.0.0.1", Events.dcc_port)

	nick = client.nickname
	await client.send(f":alice!a@peer.test PRIVMSG {nick} :{ctcp(f'DCC SEND local.bin {DCC_ADDRESS} {Events.dcc_port} 1000')}")
	await client.collect(6)
	result(len(connections) == 0, "an offer naming this Mac doesn't connect unasked")
	server.close()

	for index in range(12):
		await client.send(f":mallory!m@evil.test PRIVMSG {nick} :{ctcp(f'DCC SEND spam{index:02d}.bin {DCC_ADDRESS} {Events.dcc_port} 1000')}")
		await client.collect(0.2)

	await client.send(f":mallory!m@evil.test PRIVMSG {nick} :{ctcp(f'DCC SEND spam00.bin {DCC_ADDRESS} {Events.dcc_port} 1000')}")
	await client.collect(3)
	print("OFFERS SENT", flush=True)

	while await client.collect(3600):
		pass


async def scenario_review_dcc_send(client):
	"""(DCC) Who may take a file: alice is seen from 8.8.8.8 but connects from here
	(as from IPv4 for an IPv6 host, or through a bouncer). Run
	"Development/dev send alice <DOWNLOADS>/textual-dev-send2.bin" when asked. The
	first connection gets the file, with a note in the console; a second gets nothing."""
	name = "textual-dev-send2.bin"
	remove_downloads(name)

	nick = client.nickname

	await client.send(f":{nick}!user@client.textual.test JOIN #d")
	await client.send(f":{SERVER} 353 {nick} = #d :@{nick}")
	await client.send(f":{SERVER} 366 {nick} #d :End of /NAMES list.")
	await client.send(":alice!a@8.8.8.8 JOIN #d")
	await client.collect(1)

	data = os.urandom(50_000)
	peer = DCCSender(data)
	await peer.listen(Events.dcc_port)
	await client.send(f":alice!a@8.8.8.8 PRIVMSG {nick} :{ctcp(f'DCC SEND {name} {DCC_ADDRESS} {Events.dcc_port} {len(data)}')}")
	await wait_while_collecting(client, peer.done, 15)
	peer.close()
	await client.collect(1)

	async def wait_for_offer():
		end = time.monotonic() + 60

		while time.monotonic() < end:
			count = len(client.received)

			if not await client.collect(0.5):
				return None

			for line in client.received[count:]:
				match = re.search(r"DCC SEND \S+ \S+ (\d+) \d+", line)

				if match:
					return int(match.group(1))

		return None

	print("WAITING: send", flush=True)
	port = await wait_for_offer()
	result(port is not None, "the offer went out")

	reader, writer = await asyncio.open_connection("127.0.0.1", port)
	received = bytearray()

	while len(received) < len(data):
		chunk = await asyncio.wait_for(reader.read(65536), 10)

		if not chunk:
			break

		received.extend(chunk)
		writer.write(struct.pack(">I", len(received)))
		await writer.drain()

	result(bytes(received) == data, "the file reaches a connection from another address than alice's")

	try:
		second_reader, second_writer = await asyncio.open_connection("127.0.0.1", port)
		second = await asyncio.wait_for(second_reader.read(1024), 5)
		second_writer.close()
	except (ConnectionError, OSError):
		second = b""

	result(second == b"", "a second connection gets nothing")
	await client.collect(2)
	writer.close()

	while await client.collect(3600):
		pass


async def scenario_redirect_tls(client):
	"""(TLS) The server redirects the client (RPL_REDIR 010) to port+1; the client
	must disconnect and not follow it."""
	await client.collect(1)

	await client.send(f":{SERVER} 010 {client.nickname} 127.0.0.1 {Events.redirect_port} :Please use this server")

	try:
		await asyncio.wait_for(Events.reconnected.wait(), 15)
	except asyncio.TimeoutError:
		result(True, "client did not follow the redirect")
		return

	result(False, "client did not follow the redirect")


async def scenario_conn_tls(client):
	"""(TLS) Run "Development/dev input /conn 127.0.0.1" while this waits; the client
	must come back to this TLS port."""
	await client.collect(1)

	print("WAITING: run Development/dev input /conn 127.0.0.1", flush=True)

	try:
		await asyncio.wait_for(Events.reconnected.wait(), 60)
	except asyncio.TimeoutError:
		result(False, "client reconnected to this TLS port after /CONN")
		return

	result(True, "client reconnected to this TLS port after /CONN")


async def scenario_links(client):
	"""Joins #links and posts links with safe and unsafe schemes, then stays connected
	(Ctrl-C to stop). Only http(s), ftp, irc(s), mailto and textual may become links."""
	await client.send(f":{client.nickname}!user@client.textual.test JOIN #links")
	await client.collect(1)

	for text in ["safe https://example.com/page and ircs://irc.libera.chat/#textual",
				 "unsafe javascript:alert(document.domain) and data:text/html,hello and file:///etc/hosts",
				 "ask first: mailto:someone@example.com and textual://activate-license/TEST-KEY-1234",
				 "the build was deployed (matches the highlight keyword deploy(ed)? used to test regular expressions)"]:
		await client.send(f":friend!f@friend.test PRIVMSG #links :{text}")

	while await client.collect(3600):
		pass


# MARK: - DCC
#
# Start Textual Dev so that it downloads offers automatically and announces 127.0.0.1:
# (offers from this Mac only download unasked with -TextualDevAllowLocalFileOffers)
#   Development/dev start "-File Transfers -> File Transfer Request Reply Action" "<integer>3</integer>" \
#     -TextualDevAllowLocalFileOffers YES \
#     "-File Transfers -> File Transfer IP Address Detection Method" "<integer>2</integer>" \
#     "-File Transfers -> File Transfer Manually Entered IP Address" 127.0.0.1 \
#     "-File Transfers -> File Transfer Requests Use Reverse DCC" YES

DCC_ADDRESS = (127 << 24) | 1  # 127.0.0.1 as DCC writes it


def ctcp(text):
	return f"\x01{text}\x01"


class DCCSender:
	"""The peer side of a DCC SEND: the client connects and receives data[start:stop]."""

	def __init__(self, data, start=0, stop=None, rate=None):
		self.data = data
		self.start = start
		self.stop = stop
		self.rate = rate  # bytes a second, or all at once
		self.connections = 0
		self.acks = []
		self.done = asyncio.Event()

	async def listen(self, port):
		self.server = await asyncio.start_server(self.handle, "127.0.0.1", port)

	async def handle(self, reader, writer):
		self.connections += 1

		data = self.data[self.start:self.stop]

		if self.rate is None:
			writer.write(data)
			await writer.drain()
		else:
			chunk = max(1, self.rate // 10)

			for offset in range(0, len(data), chunk):
				writer.write(data[offset:offset + chunk])
				await writer.drain()
				await asyncio.sleep(0.1)

		# Stopping early simulates a broken transfer
		if self.stop is not None:
			await asyncio.sleep(0.5)
		else:
			try:
				while True:
					ack = await asyncio.wait_for(reader.readexactly(4), 5)
					self.acks.append(int.from_bytes(ack, "big"))
			except (asyncio.TimeoutError, asyncio.IncompleteReadError, ConnectionResetError):
				pass

		writer.close()
		self.done.set()

	def close(self):
		self.server.close()


class DCCReceiver:
	"""The peer side of a reverse DCC SEND: the client connects and sends the file."""

	def __init__(self, expected):
		self.expected = expected
		self.connections = 0
		self.received = 0
		self.done = asyncio.Event()

	async def listen(self, port):
		self.server = await asyncio.start_server(self.handle, "127.0.0.1", port)

	async def handle(self, reader, writer):
		self.connections += 1

		try:
			while self.received < self.expected:
				chunk = await asyncio.wait_for(reader.read(65536), 10)

				if not chunk:
					break

				self.received += len(chunk)

				writer.write((self.received & 0xFFFFFFFF).to_bytes(4, "big"))
				await writer.drain()
		except (asyncio.TimeoutError, ConnectionResetError):
			pass

		writer.close()
		self.done.set()

	def close(self):
		self.server.close()


async def wait_while_collecting(client, event, seconds):
	end = time.monotonic() + seconds

	while not event.is_set() and (remaining := end - time.monotonic()) > 0:
		if not await client.collect(min(remaining, 0.5)):
			return


def remove_downloads(*names):
	for name in names:
		path = os.path.join(DOWNLOADS, name)

		if os.path.exists(path):
			os.remove(path)


async def scenario_dcc_receive(client):
	"""(DCC) alice offers a 200 KB file; it arrives complete."""
	name = "textual-dev-dcc-receive.bin"
	remove_downloads(name)

	await client.collect(1)

	data = os.urandom(200_000)
	peer = DCCSender(data)
	await peer.listen(Events.dcc_port)

	await client.send(f":alice!a@peer.test PRIVMSG {client.nickname} :{ctcp(f'DCC SEND {name} {DCC_ADDRESS} {Events.dcc_port} {len(data)}')}")
	await wait_while_collecting(client, peer.done, 60)  # time to accept by hand with "Ask me"
	peer.close()

	path = os.path.join(DOWNLOADS, name)
	saved = open(path, "rb").read() if os.path.exists(path) else b""

	result(saved == data, f"{len(saved)} of {len(data)} bytes saved, identical to what was sent")

	remove_downloads(name)


async def scenario_list_large(client):
	"""(Channel List) LIST answers with 30,000 channels over about 5 s (some topics formatted, 500 about linux);
	"LIST *linux*" with only those. Answers every LIST for three minutes."""
	words = ["chat", "help", "music", "games", "dev", "news", "art", "books", "travel", "food"]
	channels = []

	for index in range(30_000):
		word = words[index % len(words)]
		name = f"#linux-{index}" if index % 60 == 0 else f"#{word}-{index}"
		people = (index * 7919) % 2000 + 1
		topic = f"\x02{word.title()}\x02 room {index}, see https://example.com/{index}" if index % 3 == 0 else f"Talk about {word} here"
		channels.append((name, people, topic))

	end = time.monotonic() + 180
	answered = 0

	while time.monotonic() < end:
		count = len(client.received)

		if not await client.collect(0.5):
			break

		for line in client.received[count:]:
			command, _, rest = line.partition(" ")

			if command.upper() != "LIST":
				continue

			mask = rest.strip().strip("*").lower()
			listed = [entry for entry in channels if mask in entry[0]] if mask else channels

			lines = [f":{SERVER} 321 {client.nickname} Channel :Users  Name"]
			lines += [f":{SERVER} 322 {client.nickname} {name} {people} :{topic}" for (name, people, topic) in listed]
			lines += [f":{SERVER} 323 {client.nickname} :End of /LIST"]

			# Over about five seconds, as a big network's list arrives
			for start in range(0, len(lines), 2000):
				await client.send_raw(("\r\n".join(lines[start:start + 2000]) + "\r\n").encode())
				await asyncio.sleep(0.3)

			answered += 1
			log("--", f"LIST {rest.strip() or '(all)'}: {len(listed)} channels")

	result(answered > 0, f"answered {answered} LIST requests")


async def scenario_review_list(client):
	"""(Browse Channels) ELIST=CMNTU, so LIST takes ">N"; 300 channels of 1 to
	300 people. "LIST >N" answers only bigger ones, and the log says which
	LIST came. Answers every LIST while connected."""
	await client.send(f":{SERVER} 005 {client.nickname} ELIST=CMNTU SAFELIST :are supported by this server")

	channels = [(f"#room-{people}", people, f"A room with {people} people") for people in range(1, 301)]

	while True:
		count = len(client.received)

		if not await client.collect(0.5):
			break

		for line in client.received[count:]:
			command, _, rest = line.partition(" ")

			if command.upper() != "LIST":
				continue

			argument = rest.strip()
			minimum = int(argument[1:]) if argument.startswith(">") and argument[1:].isdigit() else -1
			listed = [entry for entry in channels if entry[1] > minimum]

			lines = [f":{SERVER} 321 {client.nickname} Channel :Users  Name"]
			lines += [f":{SERVER} 322 {client.nickname} {name} {people} :{topic}" for (name, people, topic) in listed]
			lines += [f":{SERVER} 323 {client.nickname} :End of /LIST"]

			await client.send_raw(("\r\n".join(lines) + "\r\n").encode())

			log("--", f"LIST {argument or '(all)'}: {len(listed)} channels")


async def scenario_dcc_slow(client):
	"""(DCC) alice offers 3 MB sent at 150 KB/s (about 20 s), to watch the progress."""
	name = "textual-dev-dcc-slow.bin"
	remove_downloads(name)

	await client.collect(1)

	data = os.urandom(3_000_000)
	peer = DCCSender(data, rate=150_000)
	await peer.listen(Events.dcc_port)

	await client.send(f":alice!a@peer.test PRIVMSG {client.nickname} :{ctcp(f'DCC SEND {name} {DCC_ADDRESS} {Events.dcc_port} {len(data)}')}")
	await wait_while_collecting(client, peer.done, 120)
	peer.close()

	path = os.path.join(DOWNLOADS, name)
	saved = open(path, "rb").read() if os.path.exists(path) else b""

	result(saved == data, f"{len(saved)} of {len(data)} bytes saved, identical to what was sent")

	remove_downloads(name)


async def scenario_dcc_oversized(client):
	"""(DCC) alice announces 1000 bytes but sends 5000; only 1000 are written."""
	name = "textual-dev-dcc-oversized.bin"
	remove_downloads(name)

	await client.collect(1)

	peer = DCCSender(os.urandom(5000))
	await peer.listen(Events.dcc_port)

	await client.send(f":alice!a@peer.test PRIVMSG {client.nickname} :{ctcp(f'DCC SEND {name} {DCC_ADDRESS} {Events.dcc_port} 1000')}")
	await wait_while_collecting(client, peer.done, 15)
	peer.close()

	path = os.path.join(DOWNLOADS, name)
	size = os.path.getsize(path) if os.path.exists(path) else -1

	result(size == 1000, f"saved {size} bytes of an announced 1000 (5000 were sent)")

	remove_downloads(name)


async def scenario_dcc_dotfile(client):
	"""(DCC) alice offers ".textual-dev-dotfile"; it is saved as "_.textual-dev-dotfile"."""
	remove_downloads(".textual-dev-dotfile", "_.textual-dev-dotfile")

	await client.collect(1)

	peer = DCCSender(b"0123456789")
	await peer.listen(Events.dcc_port)

	await client.send(f":alice!a@peer.test PRIVMSG {client.nickname} :{ctcp(f'DCC SEND .textual-dev-dotfile {DCC_ADDRESS} {Events.dcc_port} 10')}")
	await wait_while_collecting(client, peer.done, 15)
	peer.close()

	result(not os.path.exists(os.path.join(DOWNLOADS, ".textual-dev-dotfile")) and
		   os.path.exists(os.path.join(DOWNLOADS, "_.textual-dev-dotfile")), "saved as _.textual-dev-dotfile, no dotfile created")

	remove_downloads(".textual-dev-dotfile", "_.textual-dev-dotfile")


async def scenario_dcc_resume_foreign(client):
	"""(DCC) A file of the offered name exists but isn't Textual's partial download:
	no RESUME (which would append to it and reveal its size); a new file is saved."""
	name = "textual-dev-foreign.txt"
	remove_downloads(name, "textual-dev-foreign_1.txt")

	foreign = b"this file belongs to someone else\n"
	os.makedirs(DOWNLOADS, exist_ok=True)
	open(os.path.join(DOWNLOADS, name), "wb").write(foreign)

	await client.collect(1)

	data = os.urandom(100)
	peer = DCCSender(data)
	await peer.listen(Events.dcc_port)

	await client.send(f":alice!a@peer.test PRIVMSG {client.nickname} :{ctcp(f'DCC SEND {name} {DCC_ADDRESS} {Events.dcc_port} {len(data)}')}")
	await wait_while_collecting(client, peer.done, 15)
	peer.close()

	resumes = client.sent(lambda line: "DCC RESUME" in line.upper())

	result(len(resumes) == 0, "no DCC RESUME for a file Textual didn't download")
	result(open(os.path.join(DOWNLOADS, name), "rb").read() == foreign, "the existing file is unchanged")
	result(os.path.exists(os.path.join(DOWNLOADS, "textual-dev-foreign_1.txt")), "the download was saved as textual-dev-foreign_1.txt")

	remove_downloads(name, "textual-dev-foreign_1.txt")


async def scenario_dcc_resume_own(client):
	"""(DCC) alice's transfer breaks after 400 of 1000 bytes; her new offer resumes it.
	mallory's ACCEPT for the same port (with a wrong position) must be ignored."""
	name = "textual-dev-resume.bin"
	remove_downloads(name)

	await client.collect(1)

	data = os.urandom(1000)
	offer = f":alice!a@peer.test PRIVMSG {client.nickname} :{ctcp(f'DCC SEND {name} {DCC_ADDRESS} {Events.dcc_port} {len(data)}')}"

	broken = DCCSender(data, stop=400)
	await broken.listen(Events.dcc_port)
	await client.send(offer)
	await wait_while_collecting(client, broken.done, 15)
	broken.close()
	await client.collect(2)

	path = os.path.join(DOWNLOADS, name)
	result(os.path.exists(path) and os.path.getsize(path) == 400, "the broken download stopped at 400 bytes")

	peer = DCCSender(data, start=400)
	await peer.listen(Events.dcc_port)

	count = len(client.received)
	await client.send(offer)
	await client.collect(2)

	resumes = [line for line in client.received[count:] if "DCC RESUME" in line.upper()]
	result(len(resumes) == 1 and " 400" in resumes[0], "the new offer is answered with DCC RESUME at 400")

	await client.send(f":mallory!m@evil.test PRIVMSG {client.nickname} :{ctcp(f'DCC ACCEPT {name} {Events.dcc_port} 1')}")
	await client.collect(1)
	await client.send(f":alice!a@peer.test PRIVMSG {client.nickname} :{ctcp(f'DCC ACCEPT {name} {Events.dcc_port} 400')}")

	await wait_while_collecting(client, peer.done, 15)
	peer.close()

	saved = open(path, "rb").read() if os.path.exists(path) else b""

	result(saved == data, f"resumed to {len(saved)} of {len(data)} bytes, identical to what was sent (mallory's ACCEPT ignored)")

	remove_downloads(name)


async def scenario_dcc_reverse_send(client):
	"""(DCC) alice sends a file, then run "Development/dev send alice <DOWNLOADS>/textual-dev-send.bin"
	when asked. mallory answers the reverse DCC offer first; the file must go to alice only."""
	name = "textual-dev-send.bin"
	remove_downloads(name)

	await client.collect(1)

	# The sandbox only opens files Textual saved itself (or the user picked)
	data = os.urandom(50_000)
	peer = DCCSender(data)
	await peer.listen(Events.dcc_port)
	await client.send(f":alice!a@peer.test PRIVMSG {client.nickname} :{ctcp(f'DCC SEND {name} {DCC_ADDRESS} {Events.dcc_port} {len(data)}')}")
	await wait_while_collecting(client, peer.done, 15)
	peer.close()
	await client.collect(1)

	print(f"WAITING: run Development/dev send alice '{os.path.join(DOWNLOADS, name)}'", flush=True)

	offer = None
	end = time.monotonic() + 60

	while offer is None and time.monotonic() < end:
		count = len(client.received)

		if not await client.collect(0.5):
			break

		for line in client.received[count:]:
			if line.upper().startswith("PRIVMSG ALICE ") and "DCC SEND" in line.upper():
				offer = line

	if offer is None:
		result(False, "Textual offered the file to alice")
		remove_downloads(name)
		return

	# DCC SEND <name> <address> 0 <size> <token>
	fields = offer.split("\x01")[1].split()
	size, token = fields[-2], fields[-1]

	result(fields[-3] == "0" and token.isdigit() and int(token) > 9999, f"reverse offer with port 0 and an unguessable token ({token})")

	mallory = DCCReceiver(int(size))
	await mallory.listen(Events.dcc_port)
	alice = DCCReceiver(int(size))
	await alice.listen(Events.dcc_port + 1)

	await client.send(f":mallory!m@evil.test PRIVMSG {client.nickname} :{ctcp(f'DCC SEND {name} {DCC_ADDRESS} {Events.dcc_port} {size} {token}')}")
	await client.collect(2)
	await client.send(f":alice!a@peer.test PRIVMSG {client.nickname} :{ctcp(f'DCC SEND {name} {DCC_ADDRESS} {Events.dcc_port + 1} {size} {token}')}")

	await wait_while_collecting(client, alice.done, 15)
	mallory.close()
	alice.close()

	result(mallory.connections == 0, "nothing was sent to mallory")
	result(alice.received == len(data), f"alice received {alice.received} of {len(data)} bytes")

	remove_downloads(name)


async def scenario_fin(client):
	"""Send a few channel lines and an ERROR, then close the connection at once
	(FIN right behind the data). Textual Dev must show every line, including the
	ERROR, and then treat the connection as closed instead of hanging."""
	await client.collect(2)

	channel = "#fin"

	await client.send(f":{client.nickname}!user@client.textual.test JOIN {channel}")

	for number in range(1, 6):
		await client.send(f":friend!f@friend.test PRIVMSG {channel} :line {number} before the server closes")

	await client.send("ERROR :Closing Link: scripted test server is closing the connection")

	check("sent 5 lines and an ERROR, then closed; check #fin shows all of them and the server shows as disconnected")


async def scenario_znc_disconnect(client):
	"""Looks like ZNC (its CAP replies come from irc.znc.in), lets the client
	join #znc, then *status says the IRC side disconnected, in German (ZNC's
	LANGUAGE setting): ZNC Additions must mark #znc as no longer joined. Join
	#znc within 6 seconds."""
	if not await client.register_with_capabilities("znc.in/self-message", server_name="irc.znc.in"):
		return

	await client.collect(6)

	result(len(client.sent(lambda line: line.upper().startswith("JOIN #ZNC"))) >= 1, "client joined #znc")

	await client.send(f":*status!znc@znc.in PRIVMSG {client.nickname} :IRC-Verbindung getrennt. Verbinde erneut...")
	await client.collect(3)

	print("-- now check in Textual: #znc is shown as not joined")

	while await client.collect(3600):
		pass


async def scenario_pong_priority(client):
	"""After registering, send 30 lines at once, e.g. Development/dev input
	--channel '#flood' "$(seq -f 'line %g' 30)". When the third PRIVMSG arrives,
	the server PINGs; with flood control on, the PONG must arrive within 2 seconds,
	ahead of the PRIVMSGs still queued."""
	await client.send(f":{client.nickname}!user@client.textual.test JOIN #flood")

	privmsgs = 0
	ping_sent_at = None
	end = time.monotonic() + 120

	while time.monotonic() < end:
		try:
			line = await asyncio.wait_for(client.read_line(), 1)
		except asyncio.TimeoutError:
			continue

		if line is None:
			result(False, "connection closed")
			return

		upper = line.upper()

		if upper.startswith("PRIVMSG"):
			privmsgs += 1

			if privmsgs == 3 and ping_sent_at is None:
				ping_sent_at = time.monotonic()
				await client.send("PING :priority-check")
		elif upper.startswith("PONG") and "priority-check" in line:
			delay = time.monotonic() - ping_sent_at
			result(delay < 2, f"PONG after {delay:.2f} s, with {privmsgs} PRIVMSGs received so far")
			return
		elif upper.startswith("PING"):
			await client.send(f":{SERVER} PONG {SERVER} {line[5:]}")

	result(False, "no PONG within two minutes")


async def scenario_cap_ls(client):
	"""Negotiate capabilities like a CAP 302 server: a two-line LS that offers
	sasl, SASL PLAIN, then CAP NEW after registration. Give the server a NickServ
	password first (Development/dev config nicknamePassword=secret connect=1).
	Textual Dev must send one REQ after the last LS line, CAP END only once SASL
	is done, and nothing but a REQ for the NEW capability after registration."""
	problems = []
	seen = set()

	async def next_line(seconds=5):
		try:
			return await asyncio.wait_for(client.read_line(), seconds)
		except asyncio.TimeoutError:
			return None

	while not {"CAP", "NICK", "USER"} <= seen:
		line = await next_line()
		if line is None:
			result(False, "no CAP LS, NICK and USER")
			return
		command, _, rest = line.partition(" ")
		seen.add(command.upper())
		if command.upper() == "NICK":
			client.nickname = rest.lstrip(":")

	await client.send(f":{SERVER} CAP * LS * :multi-prefix batch sasl=PLAIN,EXTERNAL")

	early = await next_line(1.5)
	if early is not None:
		problems.append(f"sent before the last LS line: {early}")

	await client.send(f":{SERVER} CAP * LS :server-time away-notify draft/unknown")

	request = early if early and early.upper().startswith("CAP REQ") else await next_line()
	if request is None or not request.upper().startswith("CAP REQ"):
		result(False, f"expected CAP REQ, got {request}")
		return
	wanted = request.split(":", 1)[1].split()
	for capability in ["multi-prefix", "batch", "sasl", "server-time", "away-notify"]:
		if capability not in wanted:
			problems.append(f"{capability} not requested")
	if "draft/unknown" in wanted:
		problems.append("requested an unknown capability")

	await client.send(f":{SERVER} CAP {client.nickname} ACK :{' '.join(wanted)}")

	line = await next_line()
	if line != "AUTHENTICATE PLAIN":
		result(False, f"expected AUTHENTICATE PLAIN, got {line}")
		return

	await client.send("AUTHENTICATE +")

	line = await next_line()
	if line is None or not line.startswith("AUTHENTICATE "):
		result(False, f"expected the SASL credentials, got {line}")
		return

	stray = await next_line(1.5)
	if stray is not None:
		problems.append(f"sent before SASL finished: {stray}")

	await client.send(f":{SERVER} 900 {client.nickname} {client.nickname}!user@client.textual.test {client.nickname} :You are now logged in as {client.nickname}")
	await client.send(f":{SERVER} 903 {client.nickname} :SASL authentication successful")

	line = await next_line()
	if line != "CAP END":
		result(False, f"expected CAP END after SASL, got {line}; {problems}")
		return

	await client.welcome()
	await client.collect(2)

	await client.send(f":{SERVER} CAP {client.nickname} NEW :chghost")

	start = len(client.received)
	await client.collect(2)
	after = client.received[start:]

	if "CAP REQ :chghost" not in after and "CAP REQ chghost" not in after:
		problems.append(f"no REQ for the NEW capability: {after}")

	await client.send(f":{SERVER} CAP {client.nickname} ACK :chghost")

	start = len(client.received)
	await client.collect(2)
	if any(line.upper().startswith("CAP END") for line in client.received[start:]):
		problems.append("CAP END after registration")

	result(not problems, "; ".join(problems) or "one REQ after the last LS line, END after SASL, NEW requested after registration without END")


async def scenario_protocol_fixes(client):
	"""Lines that exercise protocol fixes, checked in Textual Dev:
	#pf must list 4 users (a NAMES line starting with a known nickname used to
	drop the rest); a ZNC buffextras nickname change prints in #pf; a nested
	batch's lines print (nested first, then outer); a batch that never closes
	prints its line after about 60 seconds; "You are now an IRC operator" is
	shown twice, because -o in between clears the operator state."""
	if not await client.register_with_capabilities("batch", server_name="irc.znc.in"):
		result(False, "registration failed")
		return

	nick = client.nickname
	channel = "#pf"

	await client.send(f":{nick}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {nick} = {channel} :@{nick} friend1")
	await client.send(f":{SERVER} 353 {nick} = {channel} :friend1 friend2 friend3")
	await client.send(f":{SERVER} 366 {nick} {channel} :End of /NAMES list.")
	await client.collect(2)

	await client.send(f":*buffextras!buffextras@znc.in PRIVMSG {channel} :friend3!f@friend.test is now known as friend3b")
	await client.collect(1)

	await client.send(f":{SERVER} BATCH +outer example.test/outer")
	await client.send(f"@batch=outer :{SERVER} BATCH +inner example.test/inner")
	await client.send(f"@batch=inner :friend1!f@friend.test PRIVMSG {channel} :nested batch line")
	await client.send(f"@batch=outer :friend2!f@friend.test PRIVMSG {channel} :outer batch line")
	await client.send(f"@batch=outer :{SERVER} BATCH -inner")
	await client.send(f":{SERVER} BATCH -outer")
	await client.collect(1)

	await client.send(f":{SERVER} BATCH +stuck example.test/stuck")
	await client.send(f"@batch=stuck :friend1!f@friend.test PRIVMSG {channel} :line of a batch that never closes")

	await client.send(f":{SERVER} 381 {nick} :You are now an IRC operator")
	await client.send(f":{nick} MODE {nick} :-o")
	await client.send(f":{SERVER} 381 {nick} :You are now an IRC operator")

	await client.collect(75)

	check("sent; check #pf (4 users, friend3b, both batch lines, the stuck line after ~60 s) and the console (operator message twice)")


async def scenario_ison_split(client):
	"""Answer the ISON requests Textual Dev sends for its open queries: open
	many queries with long nicknames first (e.g. 45 of 12 characters with
	Development/dev input). Every ISON line must stay under 512 bytes, a long
	list must be split, and each line is answered with every second nickname
	online; those queries become active, the others inactive."""
	start = time.monotonic()
	rounds = []
	current = []

	while time.monotonic() - start < 100:
		try:
			line = await asyncio.wait_for(client.read_line(), 1)
		except asyncio.TimeoutError:
			if current:
				rounds.append(current)
				current = []
			continue

		if line is None:
			break

		upper = line.upper()

		if upper.startswith("PING"):
			await client.send(f":{SERVER} PONG {SERVER} {line[5:]}")
		elif upper.startswith("ISON "):
			current.append(line)
			nicknames = line[5:].lstrip(":").split()
			online = " ".join(nicknames[::2])
			await client.send(f":{SERVER} 303 {client.nickname} :{online}")

	if current:
		rounds.append(current)

	too_long = [line for round in rounds for line in round if len((line + "\r\n").encode()) > 512]
	split = [round for round in rounds if len(round) > 1]

	result(bool(rounds) and not too_long and bool(split),
		f"{len(rounds)} ISON rounds, line counts {[len(round) for round in rounds]}, longest {max((len(line) for round in rounds for line in round), default=0)} bytes, {len(too_long)} over 512")


async def scenario_casemapping(client):
	"""Nicknames compare under CASEMAPPING (rfc1459 when the server doesn't
	say): NAMES lists Nick[A], then nick{a} leaves and NICK{B} joins. #cm must
	end with 2 users (Textual Dev and NICK{B}): nick{a} is the same user as
	Nick[A] under rfc1459."""
	nick = client.nickname
	channel = "#cm"

	await client.send(f":{nick}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {nick} = {channel} :@{nick} Nick[A]")
	await client.send(f":{SERVER} 366 {nick} {channel} :End of /NAMES list.")
	await client.collect(2)

	await client.send(f":nick{{a}}!a@friend.test PART {channel} :leaving under another case")
	await client.send(f":NICK{{B}}!b@friend.test JOIN {channel}")

	await client.collect(30)

	check("sent; #cm must list 2 users (Textual Dev and NICK{B})")


async def scenario_channel_lookup(client):
	"""Channel and query lookups follow CASEMAPPING (also when it changes) and
	query renames, and highlights follow the current nickname. Afterwards:
	#Chan[1] shows messages 1, 4 and 6 but not 3; 6 is a highlight, 5 isn't
	(it names the old nickname); there is one query, Robert, with message 2
	and "after rename", and no separate robert query."""
	nick = client.nickname
	new_nick = "Renamed"
	channel = "#Chan[1]"

	await client.send(f":{nick}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {nick} = {channel} :@{nick} friend")
	await client.send(f":{SERVER} 366 {nick} {channel} :End of /NAMES list.")
	await client.collect(2)

	await client.send(":friend!f@friend.test PRIVMSG #chan{1} :1 sent to #chan{1}, the same channel under rfc1459")
	await client.send(f":Bob!b@friend.test PRIVMSG {nick} :2 before rename")
	await client.collect(2)

	await client.send(":Bob!b@friend.test NICK Robert")
	await client.collect(1)
	await client.send(f":robert!b@friend.test PRIVMSG {nick} :after rename")
	await client.collect(1)

	await client.send(f":{SERVER} 005 {nick} CASEMAPPING=ascii :are supported by this server")
	await client.send(":friend!f@friend.test PRIVMSG #chan{1} :3 sent to #chan{1} under ascii, must not show")
	await client.send(":friend!f@friend.test PRIVMSG #CHAN[1] :4 sent to #CHAN[1] under ascii")
	await client.collect(1)

	await client.send(f":{nick}!user@client.textual.test NICK {new_nick}")
	await client.collect(1)
	await client.send(f":friend!f@friend.test PRIVMSG {channel} :5 {nick}: the old nickname, no highlight")
	await client.send(f":friend!f@friend.test PRIVMSG {channel} :6 {new_nick}: the new nickname, a highlight")

	await client.collect(30)

	check("sent; check #Chan[1] and the Robert query")


async def scenario_standard_replies(client):
	"""FAIL, WARN and NOTE (standard-replies). Afterwards: #sr shows reply 1
	(its context names the channel); the console shows replies 2, 3 and 4
	(4 has a code no client knows) without a "*"; the malformed reply 5 shows
	nowhere."""
	nick = client.nickname
	channel = "#sr"

	await client.send(f":{nick}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {nick} = {channel} :@{nick}")
	await client.send(f":{SERVER} 366 {nick} {channel} :End of /NAMES list.")
	await client.collect(2)

	await client.send(f":{SERVER} FAIL PRIVMSG CANNOT_SEND {channel} :1 Your message could not be delivered")
	await client.send(f":{SERVER} WARN REHASH CERTS_EXPIRED :2 Certificate [xyz] has expired")
	await client.send(f":{SERVER} NOTE * OPER_MESSAGE :3 The server will restart soon")
	await client.send(f":{SERVER} FAIL CHATHISTORY TEXTUAL_UNKNOWN_CODE LATEST somewhere :4 A code Textual doesn't know")
	await client.send(f":{SERVER} FAIL ONLY_TWO :5 malformed, must not show")

	await client.collect(30)

	check("sent; check #sr and the console")


async def scenario_sts(client):
	"""strict-transport-security; connect to irc://localhost:6680 (a host name:
	policies never apply to IP addresses). Every plaintext connection is offered
	sts=port=6681 and must reconnect with TLS to 6681, which offers
	sts=duration=300 and stays connected. A policy is kept only when the
	certificate is validated; then the next connection goes straight to 6681.
	Runs for ten minutes."""
	pass


async def run_sasl_scram(client, variant):
	"""Shared by the sasl-scram scenarios: offers sasl=PLAIN,SCRAM-SHA-512 and
	runs the server side of SCRAM-SHA-512 for the user "scramuser" with the
	password "textual-scram" (set them in Textual first)."""
	import base64, hashlib, hmac as hmac_module

	username, password = "scramuser", "textual-scram"
	salt = os.urandom(300)  # makes the server-first longer than 400 base64 characters
	iterations = 4096
	nickname = "*"
	state = "start"
	parts = []
	auth = {}
	outcome = []

	async def send_authenticate(payload):
		encoded = base64.b64encode(payload.encode()).decode()
		chunks = [encoded[i:i + 400] for i in range(0, len(encoded), 400)] or [""]
		for chunk in chunks:
			await client.send(f"AUTHENTICATE {chunk or '+'}")
		if len(chunks[-1]) == 400:
			await client.send("AUTHENTICATE +")

	while True:
		line = await client.read_line()
		if line is None:
			break

		command, _, rest = line.partition(" ")
		command = command.upper()

		if command == "CAP" and rest.upper().startswith("LS"):
			await client.send(f":{SERVER} CAP * LS :sasl=PLAIN,SCRAM-SHA-512")
		elif command == "CAP" and rest.upper().startswith("REQ"):
			await client.send(f":{SERVER} CAP * ACK :{rest.split(' ', 1)[1].lstrip(':')}")
		elif command == "NICK":
			nickname = rest.lstrip(":")
			client.nickname = nickname
		elif command == "CAP" and rest.upper().startswith("END"):
			outcome.append("CAP END")
			break
		elif command == "AUTHENTICATE":
			data = rest.strip()

			if state == "start" and data == "SCRAM-SHA-512":
				if variant == "fallback":
					await client.send(f":{SERVER} 904 {nickname} :SASL authentication failed")
					state = "expect-plain"
				else:
					await client.send("AUTHENTICATE +")
					state = "client-first"
			elif state == "expect-plain":
				outcome.append(f"after 904: {data}")
				if data == "PLAIN":
					await client.send("AUTHENTICATE +")
					state = "plain"
				else:
					break
			elif state == "plain":
				fields = base64.b64decode(data).split(b"\0")
				if fields[-1].decode() == password:
					await client.send(f":{SERVER} 900 {nickname} {nickname}!u@h {username} :You are now logged in as {username}")
					await client.send(f":{SERVER} 903 {nickname} :SASL authentication successful")
					outcome.append("PLAIN accepted")
				else:
					await client.send(f":{SERVER} 904 {nickname} :SASL authentication failed")
			elif state == "client-first":
				parts.append("" if data == "+" else data)
				if len(data) == 400:
					continue
				message = base64.b64decode("".join(parts)).decode(); parts.clear()
				bare = message[3:]
				attributes = dict(item.split("=", 1) for item in bare.split(","))
				nonce = attributes["r"] + base64.b64encode(os.urandom(18)).decode()
				server_first = f"r={nonce},s={base64.b64encode(salt).decode()},i={iterations}"
				auth.update(bare=bare, server_first=server_first, nonce=nonce, user=attributes["n"])
				await send_authenticate(server_first)
				state = "client-final"
			elif state == "client-final":
				parts.append("" if data == "+" else data)
				if len(data) == 400:
					continue
				message = base64.b64decode("".join(parts)).decode(); parts.clear()
				without_proof, _, proof = message.rpartition(",p=")
				salted = hashlib.pbkdf2_hmac("sha512", password.encode(), salt, iterations)
				client_key = hmac_module.new(salted, b"Client Key", hashlib.sha512).digest()
				stored_key = hashlib.sha512(client_key).digest()
				auth_message = f"{auth['bare']},{auth['server_first']},{without_proof}".encode()
				signature = hmac_module.new(stored_key, auth_message, hashlib.sha512).digest()
				expected_proof = bytes(a ^ b for a, b in zip(client_key, signature))
				valid = (auth["user"] == username and base64.b64decode(proof) == expected_proof and without_proof == f"c=biws,r={auth['nonce']}")
				outcome.append(f"proof {'valid' if valid else 'INVALID'}")
				server_key = hmac_module.new(salted, b"Server Key", hashlib.sha512).digest()
				server_signature = hmac_module.new(server_key, auth_message, hashlib.sha512).digest()
				if variant in ("badsig", "badsig-success"):
					server_signature = bytes(64)
				if variant == "noproof":
					# Success without ever sending the server signature
					await client.send(f":{SERVER} 900 {nickname} {nickname}!u@h {username} :You are now logged in as {username}")
					await client.send(f":{SERVER} 903 {nickname} :SASL authentication successful")
					state = "done"
					continue
				await send_authenticate("v=" + base64.b64encode(server_signature).decode())
				state = "server-final"
			elif state == "server-final":
				outcome.append(f"after server-final: {data}")
				if data == "+":
					await client.send(f":{SERVER} 900 {nickname} {nickname}!u@h {username} :You are now logged in as {username}")
					await client.send(f":{SERVER} 903 {nickname} :SASL authentication successful")
				elif data == "*" and variant == "badsig-success":
					# Ignores the abort and claims success
					await client.send(f":{SERVER} 903 {nickname} :SASL authentication successful")
				elif data == "*":
					await client.send(f":{SERVER} 906 {nickname} :SASL authentication aborted")
				state = "done"
			elif state == "done" and data == "PLAIN":
				outcome.append("PLAIN after the abort")

	print(f"CHECK: {outcome}", flush=True)

	if variant == "badsig":
		result(outcome == ["proof valid", "after server-final: *", "CAP END"],
			"the client aborted on the wrong server signature and didn't fall back to PLAIN")
	elif variant == "badsig-success":
		result(outcome == ["proof valid", "after server-final: *"],
			"the client disconnected when the server answered its abort with success")
	elif variant == "noproof":
		result(outcome == ["proof valid"],
			"the client disconnected when the server reported success without its signature")
	elif variant == "fallback":
		result(outcome == ["after 904: PLAIN", "PLAIN accepted", "CAP END"], "the client fell back to PLAIN after 904")
	else:
		result(outcome == ["proof valid", "after server-final: +", "CAP END"],
			"SCRAM-SHA-512 with a long server-first, the server signature checked and the final + sent")

	if "CAP END" in outcome:
		await client.welcome()
		await client.collect(30)


def p256_verify(public_key, digest, signature):
	"""ECDSA P-256 verification of a DER signature over digest (taken as the hash, as
	Atheme does with the challenge); public_key is compressed. Plain Python: the VM's
	Python has no crypto package."""
	p = 0xffffffff00000001000000000000000000000000ffffffffffffffffffffffff
	n = 0xffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551
	b = 0x5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b
	g = (0x6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296,
		0x4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5)

	def add(first, second):
		if first is None:
			return second
		if second is None:
			return first
		if first[0] == second[0] and (first[1] + second[1]) % p == 0:
			return None
		if first == second:
			slope = (3 * first[0] * first[0] - 3) * pow(2 * first[1], -1, p) % p
		else:
			slope = (second[1] - first[1]) * pow(second[0] - first[0], -1, p) % p
		x = (slope * slope - first[0] - second[0]) % p
		return (x, (slope * (first[0] - x) - first[1]) % p)

	def multiply(k, point):
		total = None
		while k:
			if k & 1:
				total = add(total, point)
			point = add(point, point)
			k >>= 1
		return total

	x = int.from_bytes(public_key[1:], "big")
	y = pow((x * x * x - 3 * x + b) % p, (p + 1) // 4, p)
	if (y & 1) != (public_key[0] & 1):
		y = p - y

	try:
		if signature[0] != 0x30 or signature[2] != 0x02:
			return False
		r_length = signature[3]
		r = int.from_bytes(signature[4:4 + r_length], "big")
		offset = 4 + r_length
		if signature[offset] != 0x02:
			return False
		s = int.from_bytes(signature[offset + 2:offset + 2 + signature[offset + 1]], "big")
	except IndexError:
		return False

	if not (0 < r < n and 0 < s < n):
		return False

	w = pow(s, -1, n)
	point = add(multiply(int.from_bytes(digest, "big") * w % n, g), multiply(r * w % n, (x, y)))
	return point is not None and point[0] % n == r


async def run_sasl_ecdsa(client, variant):
	"""Shared by the sasl-ecdsa scenarios: offers sasl=PLAIN,ECDSA-NIST256P-CHALLENGE
	and runs Atheme's side of it for the account "ecdsauser", whose registered key is the
	one in ~/ecdsa/k.pem (import it in Textual, set username=ecdsauser). "wrongkey": the
	account has another key, so the signature fails with 904 and PLAIN must follow."""
	import base64

	username = "ecdsauser"
	registered_key = base64.b64decode("A2D+1LolWp0xyWHrdMY1bWjASbiSO2H6bOZpYi5g8p+2")
	if variant == "wrongkey":
		registered_key = base64.b64decode("A2sX0fLhLEJH+Lzm5WOkQPJ3A32BLeszoPShOUXYmMKW")  # the generator
	nickname = "*"
	state = "start"
	challenge = b""
	outcome = []

	while True:
		line = await client.read_line()
		if line is None:
			break

		command, _, rest = line.partition(" ")
		command = command.upper()

		if command == "CAP" and rest.upper().startswith("LS"):
			await client.send(f":{SERVER} CAP * LS :sasl=PLAIN,ECDSA-NIST256P-CHALLENGE")
		elif command == "CAP" and rest.upper().startswith("REQ"):
			await client.send(f":{SERVER} CAP * ACK :{rest.split(' ', 1)[1].lstrip(':')}")
		elif command == "NICK":
			nickname = rest.lstrip(":")
			client.nickname = nickname
		elif command == "CAP" and rest.upper().startswith("END"):
			outcome.append("CAP END")
			break
		elif command == "AUTHENTICATE":
			data = rest.strip()

			if state == "start":
				outcome.append(f"mechanism {data}")
				await client.send("AUTHENTICATE +")
				state = "plain" if data == "PLAIN" else "account"
			elif state == "account":
				account = base64.b64decode(data).decode()
				outcome.append(f"account {account}")
				challenge = os.urandom(32)
				await client.send(f"AUTHENTICATE {base64.b64encode(challenge).decode()}")
				state = "signature"
			elif state == "signature":
				valid = p256_verify(registered_key, challenge, base64.b64decode(data))
				outcome.append(f"signature {'valid' if valid else 'invalid'}")
				if valid:
					await client.send(f":{SERVER} 900 {nickname} {nickname}!u@h {username} :You are now logged in as {username}")
					await client.send(f":{SERVER} 903 {nickname} :SASL authentication successful")
				else:
					await client.send(f":{SERVER} 904 {nickname} :SASL authentication failed")
				state = "start"
			elif state == "plain":
				fields = base64.b64decode(data).split(b"\0")
				outcome.append(f"PLAIN as {fields[1].decode()}")
				await client.send(f":{SERVER} 900 {nickname} {nickname}!u@h {username} :You are now logged in as {username}")
				await client.send(f":{SERVER} 903 {nickname} :SASL authentication successful")
				state = "done"

	print(f"CHECK: {outcome}", flush=True)

	mechanism = "mechanism ECDSA-NIST256P-CHALLENGE"
	if variant == "wrongkey":
		result(outcome == [mechanism, f"account {username}", "signature invalid", "mechanism PLAIN", f"PLAIN as {username}", "CAP END"],
			"the signature from the wrong key failed with 904 and the client logged in with PLAIN next")
	else:
		result(outcome == [mechanism, f"account {username}", "signature valid", "CAP END"],
			"ECDSA-NIST256P-CHALLENGE first: the account name, then a signature the registered key verifies")

	if "CAP END" in outcome:
		await client.welcome()
		await client.collect(30)


async def scenario_sasl_ecdsa(client):
	"""ECDSA-NIST256P-CHALLENGE (import ~/ecdsa/k.pem as the login key, set
	username=ecdsauser): tried before PLAIN, account name then a valid signature."""
	await run_sasl_ecdsa(client, "ok")


async def scenario_sasl_ecdsa_wrongkey(client):
	"""The account has another key: 904, then PLAIN (set a nicknamePassword too)."""
	await run_sasl_ecdsa(client, "wrongkey")


async def scenario_sasl_scram(client):
	"""SCRAM-SHA-512 (set username=scramuser nicknamePassword=textual-scram):
	the server-first is longer than 400 characters (reassembly), the proof must
	be valid, the client must check the server signature and send the final +."""
	await run_sasl_scram(client, "ok")


async def scenario_sasl_scram_fallback(client):
	"""SCRAM-SHA-512 fails with 904 (an account without SCRAM credentials): the
	client must try PLAIN next and log in with it."""
	await run_sasl_scram(client, "fallback")


async def scenario_sasl_scram_badsig_success(client):
	"""Wrong server signature; the client aborts, the server answers 903 anyway:
	the client must disconnect instead of counting itself logged in."""
	await run_sasl_scram(client, "badsig-success")


async def scenario_sasl_scram_noproof(client):
	"""The server answers the client-final with 903 and never proves it knows the
	password: the client must disconnect instead of finishing registration."""
	await run_sasl_scram(client, "noproof")


async def scenario_sasl_scram_badsig(client):
	"""The server sends a wrong signature: the client must abort (AUTHENTICATE *)
	and must not fall back to PLAIN with the password."""
	await run_sasl_scram(client, "badsig")


async def scenario_chathistory(client):
	"""draft/chathistory without ZNC playback. Connection 1: #ch gets line 1
	(msgid m1), then the server drops the connection. Connection 2 (the
	reconnect): after the client joins #ch it must send CHATHISTORY LATEST #ch
	msgid=m1; the batch holds line 1 again, line 2 (missed) and line 3 (our own,
	sent from another client). #ch must show 1 once, then 2 and 3, without a
	notification. Runs for five minutes."""
	pass


async def scenario_review_missed(client):
	"""Missed private messages and mentions notify after a history fetch.
	Connection 1: #mac with alice and bob, a line in #mac and a private
	message from alice (her query opens); say "drop" and the server drops the
	connection (put another app in front before the reconnect). Connection 2:
	the history for #mac holds 3 mentions, 2 plain lines and 1 of our own;
	alice's holds 1 private message; no read markers. Expected: one
	notification "alice: …" and one "3 mentions in #mac", nothing else.
	Runs for five minutes."""
	pass


async def scenario_chathistory_time(client):
	"""draft/chathistory on a server that only takes times, as soju does
	(MSGREFTYPES=timestamp). Connection 1: #ch gets line 1, a private message
	from gina opens her query, then the server drops the connection. Connection
	2: the client must ask for #ch and gina by timestamp= (never msgid=), ask
	CHATHISTORY TARGETS, and ask MARKREAD gina after her history. #ch shows line 1
	once, the missed lines and "Only the latest 100 missed messages", and an
	old invite as a line, with no notification and no join. dana's query opens
	from TARGETS; NickServ (a notice only) opens none; *status isn't asked for.
	Runs for five minutes."""
	pass


async def scenario_event_playback(client):
	"""draft/event-playback and draft/pre-away. Connection 1: #ch with
	gina, bob, dave and erin, line 1 (msgid m1); say "drop" (after /away, to
	test pre-away) and the server drops the connection. Connection 2: AWAY before
	CAP END is noted; the CHATHISTORY batch holds line 1 again, an event from
	before the drop, the client's own JOIN, events from the gap (carol joins, bob
	parts, dave quits, erin is now erin2, the topic, +o, a kick), line 2 (missed)
	and an event after the request. Only the gap's events and line 2 must show;
	the member list stays NAMES' (no carol). Runs for five minutes."""
	pass


async def scenario_many_channels(client):
	"""Measurements with many channels, as many-50 and many-200."""
	pass


async def scenario_backlog(client):
	"""A bouncer's backlog: on every connection, 400 lines each in #c1 to #c100,
	sent as fast as the client reads them, right after each join."""
	pass


async def scenario_safety(client):
	"""Safety checks. Offers sasl=PLAIN on a plaintext connection (give the
	server a password: the console warns once). Puts the client in #safe and
	sends a JOIN of "badname", which must make no channel. Say "dcc" for a
	file offer from alice. Runs until stopped."""
	if not await client.register_with_capabilities("sasl=PLAIN server-time"):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #safe")
	await client.send(f":{SERVER} 353 {me} = #safe :{me} alice")
	await client.send(f":{SERVER} 366 {me} #safe :End of /NAMES list.")
	await client.send(f":{me}!user@client.textual.test JOIN badname")

	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			if command.upper() == "PRIVMSG" and rest.endswith(" :dcc"):
				await client.send(f":alice!a@peer.test PRIVMSG {me} :{ctcp('DCC SEND notes.txt 127.0.0.1 7777 1000')}")
		seen = len(client.received)


async def scenario_small_fixes(client):
	"""#small with alice. /whois alice: Solanum's 4-parameter 338 and an away
	line, every time. "mode": a 324 for #listed (join it first; the server
	ignores that join, so it stays unjoined): "Mode is +nt". "newnick NAME"
	renames the client, then a long message must fit the new prefix. A bot joins
	with server-time and the bot tag: it gets its badge. /setname is noted.
	Runs until stopped."""
	client.isupport_extra = "BOT=B"

	if not await client.register_with_capabilities("batch server-time message-tags setname chghost away-notify"):
		return

	me = client.nickname

	def stamp():
		moment = datetime.datetime.now(datetime.timezone.utc)
		return moment.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (moment.microsecond // 1000)

	await client.send(f":{me}!user@client.textual.test JOIN #small")
	await client.send(f":{SERVER} 353 {me} = #small :{me} alice")
	await client.send(f":{SERVER} 366 {me} #small :End of /NAMES list.")
	await client.collect(1)
	await client.send(f"@time={stamp()};bot :botty!b@bots.test JOIN #small")

	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			command = command.upper()
			if command == "WHOIS":
				await client.send(f":{SERVER} 311 {me} alice a peer.test * :Alice")
				await client.send(f":{SERVER} 338 {me} alice 203.0.113.9 :actually using host")
				await client.send(f":{SERVER} 301 {me} alice :gone fishing")
				await client.send(f":{SERVER} 318 {me} alice :End of /WHOIS list.")
			elif command == "SETNAME":
				result(rest.lstrip(":") == "New Real Name", f"SETNAME: {rest!r}")
			elif command == "TAGMSG" or command.startswith("@"):
				log("typing", line)
			elif command == "PRIVMSG":
				target, _, text = rest.partition(" :")
				if text == "highlight":
					await asyncio.sleep(4)
					await client.send(f":alice!a@peer.test PRIVMSG {target} :{me}: are you there?")
				elif text == "mode":
					await client.send(f":{SERVER} 324 {me} #listed +nt")
				elif text.startswith("newnick "):
					new = text.split(" ", 1)[1]
					await client.send(f":{me}!user@client.textual.test NICK :{new}")
					me = new
				elif len(text) > 200:
					relayed = len(f":{me}!user@client.textual.test PRIVMSG {target} :{text}".encode()) + 2
					result(relayed <= 512, f"{relayed} bytes relayed for a piece, with the new prefix")
		seen = len(client.received)


async def scenario_scrollback_hole(client):
	"""A hole in the saved lines. #hole gets older-001 to older-260. Say
	"refuse": it is refused (404), so Delete takes the line out. Say "more" for
	newer-001 to newer-260. Scrolling up must then reach older-001: a hole
	must not read as the end of the history. Runs until stopped."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	async def say(prefix):
		for number in range(1, 261):
			await client.send(f":alice!a@peer.test PRIVMSG #hole :{prefix}-{number:03d}")

	await client.send(f":{me}!user@client.textual.test JOIN #hole")
	await client.send(f":{SERVER} 353 {me} = #hole :{me} alice")
	await client.send(f":{SERVER} 366 {me} #hole :End of /NAMES list.")
	await say("older")

	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			if command.upper() != "PRIVMSG":
				continue
			if rest.endswith(" :refuse"):
				await client.send(f":{SERVER} 404 {me} #hole :Cannot send to channel (+m)")
			elif rest.endswith(" :more"):
				await say("newer")
		seen = len(client.received)


async def scenario_network_icon(client):
	"""Network icon: the welcome names draft/ICON (Ergo's GitHub picture,
	with {size}). Say "other" anywhere for a 005 naming another icon (IRCv3's),
	"plain" for one with an http:// address (ignored, the icon stays). Connect to
	a scenario without an icon (e.g. bots) to see it removed. Stays connected."""
	client.isupport_extra = "draft/ICON=https://github.com/ergochat.png?size={size}"

	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #icons")
	await client.send(f":{SERVER} 353 {me} = #icons :{me} alice")
	await client.send(f":{SERVER} 366 {me} #icons :End of /NAMES list.")

	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			if command.upper() != "PRIVMSG":
				continue
			if rest.endswith(" :other"):
				await client.send(f":{SERVER} 005 {me} draft/ICON=https://github.com/ircv3.png?size={{size}} :are supported by this server")
			elif rest.endswith(" :plain"):
				await client.send(f":{SERVER} 005 {me} draft/ICON=http://example.com/icon.png :are supported by this server")
		seen = len(client.received)


async def scenario_websocket(client):
	"""WebSocket, on ws://127.0.0.1:<port>: the path picks the subprotocol
	(any: the client's first choice; /text: text.ircv3.net; /none: none;
	/missing: HTTP 404). #ws with alice. Say "latin" for a line in Latin-1
	(binary only), "close" for a close frame. Each connection ends with a RESULT
	line: messages in the agreed frame type, none with a line ending. Runs until
	stopped."""
	pass


async def scenario_replies(client):
	"""Replies: message-tags and echo-message. #replies with alice, bob
	and carol: alice asks (msgid a1), bob answers her (+reply=a1), carol answers
	a message the client never saw (+reply=old1). Every PRIVMSG the client sends
	is echoed with a new msgid and its client tags (so a reply shows its quote);
	"more" makes alice say another line (msgid a2). Reactions: bob and
	carol 👍 alice's question, alice 🎉 bob's answer; "unreact" takes carol's 👍
	back. Deleting (draft/message-redaction): the client's own messages
	are deleted (REDACT sent back), others' refused (FAIL REDACT) unless "op"
	made it an operator; "bobdel" has bob delete his last answer, "moddel" has
	dave delete carol's last line with a reason. Stays connected; the log
	shows the tags of each message."""
	if not await client.register_with_capabilities("message-tags echo-message server-time batch draft/message-redaction standard-replies"):
		return

	# New message IDs every run, as a real server gives (a1 → a1.<run>)
	import re
	run = format(int(time.time()) % 0xfffff, "x")

	def unique(line):
		line = re.sub(r"(msgid|\+reply)=([A-Za-z0-9]+)", lambda m: f"{m.group(1)}={m.group(2)}.{run}", line)
		return re.sub(r" REDACT (\S+) ([A-Za-z0-9]+)(?= |$)", lambda m: f" REDACT {m.group(1)} {m.group(2)}.{run}", line)

	plain_send = client.send

	async def send(line, raw=None):
		await plain_send(unique(line))

	client.send = send

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #replies")
	await client.send(f":{SERVER} 353 {me} = #replies :{me} alice bob carol dave erin")
	await client.send(f":{SERVER} 366 {me} #replies :End of /NAMES list.")
	await client.send("@msgid=a1 :alice!a@alice.test PRIVMSG #replies :Has anyone tried the new build yet?")
	await client.send("@msgid=b1;+reply=a1 :bob!b@bob.test PRIVMSG #replies :Yes, works fine for me")
	await client.send("@msgid=c1;+reply=old1 :carol!c@carol.test PRIVMSG #replies :That was before your time")
	await client.send("@+draft/react=👍;+reply=a1 :bob!b@bob.test TAGMSG #replies")
	await client.send("@+draft/react=👍;+reply=a1 :carol!c@carol.test TAGMSG #replies")
	await client.send("@+draft/react=🎉;+reply=b1 :alice!a@alice.test TAGMSG #replies")
	await client.send("@msgid=d1 :dave!d@dave.test PRIVMSG #replies :Release notes for the beta are up: https://textualapp.com")
	await client.send("@msgid=a3;+reply=d1 :alice!a@alice.test PRIVMSG #replies :Thanks! Reading them now")
	await client.send("@+draft/react=❤️;+reply=d1 :alice!a@alice.test TAGMSG #replies")
	await client.send("@+draft/react=❤️;+reply=d1 :bob!b@bob.test TAGMSG #replies")
	await client.send("@+draft/react=❤️;+reply=d1 :erin!r@erin.test TAGMSG #replies")
	await client.send("@msgid=r1 :erin!r@erin.test PRIVMSG #replies :Is anyone else seeing the reconnect problem on macOS 14?")
	await client.send("@msgid=b2;+reply=r1 :bob!b@bob.test PRIVMSG #replies :Only once, right after the Mac woke from sleep")
	await client.send("@+draft/react=😮;+reply=r1 :dave!d@dave.test TAGMSG #replies")
	await client.send("@msgid=c2 :carol!c@carol.test PRIVMSG #replies :I'll try to reproduce it this afternoon")

	seen = 0
	echoed = 0
	operator = False

	while await client.collect(1):
		for line in client.received[seen:]:
			tags = ""
			rest_of_line = line
			if line.startswith("@"):
				tags, _, rest_of_line = line[1:].partition(" ")
			command, _, rest = rest_of_line.partition(" ")
			if command.upper() == "REDACT":
				target, _, msgid = rest.partition(" ")
				msgid = msgid.split(" ")[0].lstrip(":")
				if msgid.startswith("me") or operator:
					await plain_send(f":{me}!user@client.textual.test REDACT {target} {msgid}")
				else:
					await plain_send(f":{SERVER} FAIL REDACT REDACT_FORBIDDEN {target} {msgid} :You are not allowed to delete this message")
				continue
			if command.upper() not in ("PRIVMSG", "NOTICE", "TAGMSG"):
				continue
			client_tags = [tag for tag in tags.split(";") if tag.startswith("+")]
			log("··", f"client tags: {';'.join(client_tags) or 'none'}")
			echoed += 1
			echo_tags = ";".join([f"msgid=me{echoed}.{run}"] + client_tags)
			await plain_send(f"@{echo_tags} :{me}!user@client.textual.test {command.upper()} {rest}")
			if command.upper() == "PRIVMSG" and rest.endswith(" :more"):
				await client.send("@msgid=a2 :alice!a@alice.test PRIVMSG #replies :Another question: does it run on macOS 14?")
			elif command.upper() == "PRIVMSG" and rest.endswith(" :unreact"):
				await client.send("@+draft/unreact=👍;+reply=a1 :carol!c@carol.test TAGMSG #replies")
			elif command.upper() == "PRIVMSG" and rest.endswith(" :op"):
				operator = True
				await client.send(f":ChanServ!ChanServ@services.textual.test MODE #replies +o {me}")
			elif command.upper() == "PRIVMSG" and rest.endswith(" :bobdel"):
				await client.send(":bob!b@bob.test REDACT #replies b2")
			elif command.upper() == "PRIVMSG" and rest.endswith(" :moddel"):
				await client.send(":dave!d@dave.test REDACT #replies c2 :Off topic")
		seen = len(client.received)


async def run_failed_sends(client, capabilities):
	"""Failed sends: in #failed (with alice and bob) a message with "nope"
	is refused the first time (404 Cannot send to channel; sent again, it
	goes through, as after Resend), one with "spam" gets FAIL PRIVMSG
	(matched only with labels), a message to ghost gets 401 No such nick;
	others are taken (echoed with echo-message, ACK with labels only). The
	answers carry the message's label when it has one. Stays connected."""
	if not await client.register_with_capabilities(capabilities):
		return

	me = client.nickname
	echo = "echo-message" in capabilities.split(" ")

	await client.send(f":{me}!user@client.textual.test JOIN #failed")
	await client.send(f":{SERVER} 353 {me} = #failed :{me} alice bob")
	await client.send(f":{SERVER} 366 {me} #failed :End of /NAMES list.")
	await client.send(":alice!a@alice.test PRIVMSG #failed :Moderation is on in here today, careful")

	seen = 0
	echoed = 0
	refused = set()

	while await client.collect(1):
		for line in client.received[seen:]:
			tags = ""
			rest_of_line = line
			if line.startswith("@"):
				tags, _, rest_of_line = line[1:].partition(" ")
			command, _, rest = rest_of_line.partition(" ")
			command = command.upper()
			label = next((tag[6:] for tag in tags.split(";") if tag.startswith("label=")), None)
			prefix = f"@label={label} " if label else ""
			log("··", f"label: {label or 'none'}")
			if command not in ("PRIVMSG", "NOTICE"):
				continue
			target, _, text = rest.partition(" ")
			text = text[1:] if text.startswith(":") else text
			if target.lower() == "ghost":
				await client.send(f"{prefix}:{SERVER} 401 {me} ghost :No such nick/channel")
			elif "nope" in text and text not in refused:
				refused.add(text)
				await client.send(f"{prefix}:{SERVER} 404 {me} {target} :Cannot send to channel (+m)")
			elif "spam" in text:
				await client.send(f"{prefix}:{SERVER} FAIL {command} MESSAGE_REJECTED {target} :Your message looked like spam")
			elif echo:
				echoed += 1
				echo_tags = ";".join(([f"label={label}"] if label else []) + [f"msgid=f{echoed}"])
				await client.send(f"@{echo_tags} :{me}!user@client.textual.test {command} {rest}")
			elif label:
				await client.send(f"@label={label} :{SERVER} ACK")
		seen = len(client.received)


async def scenario_failed_sends(client):
	"""Failed sends with echo-message and labeled-response (exact matching); see run_failed_sends."""
	await run_failed_sends(client, "message-tags echo-message labeled-response batch server-time standard-replies")


async def scenario_failed_sends_plain(client):
	"""Failed sends without echo-message or labels (only a single message to the target counts)."""
	await run_failed_sends(client, "server-time")


async def scenario_failed_sends_echo(client):
	"""Failed sends with echo-message but no labels (the oldest message not echoed counts)."""
	await run_failed_sends(client, "message-tags echo-message server-time standard-replies")


class UploadHost:
	"""A draft/FILEHOST upload address (HTTP, on the scenario's port + 20):
	OPTIONS answers with Accept-Post, POST /upload keeps the file and answers
	201 with a relative Location, GET serves it back. Logs each upload's
	headers, the account in Authorization, and whether a JPEG still has
	metadata (Exif or GPS). A file whose name has "toolarge" gets 413, one
	with "slow" is read at about 1 MB a second."""
	def __init__(self):
		self.files = {}
		self.count = 0

	async def listen(self, port):
		self.server = await asyncio.start_server(self.handle, "127.0.0.1", port)

	async def handle(self, reader, writer):
		try:
			while True:
				request = await reader.readline()
				if not request:
					break
				method, path, _ = request.decode("latin-1").split(" ", 2)
				headers = {}
				while True:
					line = (await reader.readline()).decode("latin-1").rstrip("\r\n")
					if not line:
						break
					name, _, value = line.partition(":")
					headers[name.strip().lower()] = value.strip()
				length = int(headers.get("content-length", "0"))
				if "slow" in headers.get("content-disposition", ""):
					# A file named "slow…" arrives at about 1 MB a second (progress, Cancel)
					body = b""
					while len(body) < length:
						body += await reader.readexactly(min(65536, length - len(body)))
						await asyncio.sleep(0.06)
				else:
					body = await reader.readexactly(length)
				await self.answer(writer, method, path, headers, body)
		except (asyncio.IncompleteReadError, ConnectionError, ValueError):
			pass
		writer.close()

	async def answer(self, writer, method, path, headers, body):
		def respond(status, extra=None, content=b""):
			lines = [f"HTTP/1.1 {status}", f"Content-Length: {len(content)}"] + (extra or [])
			writer.write(("\r\n".join(lines) + "\r\n\r\n").encode() + content)

		if method == "OPTIONS":
			log("http", f"OPTIONS {path}")
			respond("204 No Content", ["Allow: OPTIONS, POST", "Accept-Post: */*"])
		elif method == "POST" and path.startswith("/custom"):
			# Like a typical file host: a form with the file in "file",
			# "Authorization: Bearer test-token", the link in a JSON answer
			import re
			authorization = headers.get("authorization", "")
			field = re.search(rb'name="([^"]*)"; filename="([^"]*)"', body)
			log("http", f"POST {path} {headers.get('content-type', '').split(';')[0]} {len(body)} bytes, authorization {authorization or 'none'}, field {field.group(1).decode() if field else '-'}, name {field.group(2).decode() if field else '-'}")
			if authorization != "Bearer test-token":
				respond("401 Unauthorized", ["Content-Type: application/json"], b'{"error": "Missing or wrong token"}')
				return
			name = field.group(2).decode() if field else "file"
			self.count += 1
			stored = f"/files/{self.count}-{name}"
			start = body.find(b"\r\n\r\n", field.end()) + 4 if field else 0
			end = body.rfind(b"\r\n--")
			self.files[stored] = ("application/octet-stream", body[start:end])
			host = headers.get("host", "127.0.0.1")
			answer = f'{{"files": [{{"url": "http://{host}{stored}"}}]}}'.encode()
			respond("200 OK", ["Content-Type: application/json"], answer)
		elif method == "POST":
			import base64, re
			authorization = headers.get("authorization", "")
			account = "none"
			if authorization.startswith("Basic "):
				account = base64.b64decode(authorization[6:]).decode("utf-8", "replace").split(":")[0] + " (with password)"
			disposition = headers.get("content-disposition", "")
			name = (re.search(r'filename="([^"]*)"', disposition) or re.search(r"filename\*=UTF-8''(\S+)", disposition))
			name = name.group(1) if name else "file"
			metadata = "-"
			if headers.get("content-type", "").startswith("image/"):
				metadata = "Exif/GPS present" if (b"Exif\0\0" in body or b"GPS" in body) else "no Exif/GPS"
			log("http", f"POST {path} {headers.get('content-type')} {len(body)} bytes, name {name}, account {account}, {metadata}")
			if "toolarge" in name:
				respond("413 Content Too Large")
				return
			self.count += 1
			stored = f"/files/{self.count}-{name}"
			self.files[stored] = (headers.get("content-type", "application/octet-stream"), body)
			respond("201 Created", [f"Location: {stored}"])
		elif method in ("GET", "HEAD") and path in self.files:
			content_type, content = self.files[path]
			respond("200 OK", [f"Content-Type: {content_type}"], content if method == "GET" else b"")
		else:
			respond("404 Not Found")
		await writer.drain()


async def run_uploads(client, capabilities, offer=True, address=None):
	"""Uploads: the welcome names draft/FILEHOST (an HTTP address on
	the port + 20, see UploadHost) unless offer is False. #uploads with alice.
	Stays connected."""
	host = UploadHost()
	port = Events.redirect_port - 1 + 20
	await host.listen(port)

	if offer:
		client.isupport_extra = f"draft/FILEHOST={address or f'http://127.0.0.1:{port}/upload'}"

	if not await client.register_with_capabilities(capabilities):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #uploads")
	await client.send(f":{SERVER} 353 {me} = #uploads :{me} alice")
	await client.send(f":{SERVER} 366 {me} #uploads :End of /NAMES list.")
	await client.send(":alice!a@alice.test PRIVMSG #uploads :Drop a picture in here!")

	while await client.collect(1):
		pass


async def scenario_uploads(client):
	"""Uploads without signing in: draft/FILEHOST over HTTP; see run_uploads."""
	await run_uploads(client, "message-tags server-time")


async def scenario_uploads_own(client):
	"""Uploads where the network offers none: set up your own address,
	http://127.0.0.1:<port + 20>/custom with "Authorization: Bearer test-token"
	and the link from $json:files[0].url$ (see UploadHost)."""
	await run_uploads(client, "message-tags server-time", offer=False)


async def scenario_uploads_sasl(client):
	"""Uploads after SASL PLAIN (any login works): the upload should carry it."""
	await run_uploads(client, "message-tags server-time sasl")


async def scenario_review_upload_login(client):
	"""Uploads after SASL PLAIN to another host than the server's
	(https://localhost:<port + 20>/upload while connected to 127.0.0.1):
	the first upload asks whether to send the login there. The upload
	itself fails (the upload host speaks no TLS)."""
	await run_uploads(client, "message-tags server-time sasl", address=f"https://localhost:{Events.redirect_port - 1 + 20}/upload")


async def scenario_sasl_new(client):
	"""SASL 3.2 (set nicknamePassword=textual-new first): registration without
	sasl; two seconds later the server sends CAP NEW :sasl=PLAIN. The client
	must request it and log in with PLAIN (AUTHENTICATE after registration).
	Stays connected."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	await client.collect(2)
	await client.send(f":{SERVER} CAP {me} NEW :sasl=PLAIN,EXTERNAL")

	authenticated = False
	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			command = command.upper()
			if command == "CAP" and rest.upper().startswith("REQ"):
				await client.send(f":{SERVER} CAP {me} ACK :{rest.split(' ', 1)[1].lstrip(':')}")
			elif command == "AUTHENTICATE" and rest == "PLAIN":
				await client.send("AUTHENTICATE +")
			elif command == "AUTHENTICATE" and rest not in ("PLAIN", "*", "+"):
				import base64
				try:
					parts = base64.b64decode(rest).split(b"\0")
				except Exception:
					parts = []
				ok = len(parts) == 3 and parts[2] == b"textual-new"
				result(ok, f"PLAIN after registration with {parts[1:2]!r}")
				if ok:
					await client.send(f":{SERVER} 900 {me} {me}!user@client.textual.test {parts[1].decode()} :You are now logged in as {parts[1].decode()}")
					await client.send(f":{SERVER} 903 {me} :SASL authentication successful")
					authenticated = True
				else:
					await client.send(f":{SERVER} 904 {me} :SASL authentication failed")
		seen = len(client.received)


async def scenario_utf8only(client):
	"""UTF8ONLY (set the server's primary encoding to Latin-1 first, e.g. config
	primaryEncoding=5). The server advertises UTF8ONLY and NETWORK=UTF8\\x20Test;
	#u gets line 1 with a Latin-1 byte (must show "caf" + U+FFFD + " x") and
	line 2 in UTF-8. Then type "café ☃" in #u: it must arrive as UTF-8."""
	nick = client.nickname
	await client.send(f":{SERVER} 005 {nick} UTF8ONLY NETWORK=UTF8\\x20Test :are supported by this server")
	await client.send(f":{nick}!user@client.textual.test JOIN #u")
	await client.send(f":{SERVER} 353 {nick} = #u :@{nick} gina")
	await client.send(f":{SERVER} 366 {nick} #u :End of /NAMES list.")
	await client.collect(1)
	await client.send_raw(b":gina!g@friend.test PRIVMSG #u :1 caf\xe9 x\r\n")
	await client.send(":gina!g@friend.test PRIVMSG #u :2 caf\u00e9 \u2713 in UTF-8")

	print("WAITING: type caf\u00e9 \u2603 in #u", flush=True)
	end = time.monotonic() + 120
	while time.monotonic() < end:
		try:
			data = await asyncio.wait_for(client.reader.readline(), 1)
		except asyncio.TimeoutError:
			continue
		if not data:
			break
		if data.startswith(b"PING"):
			await client.send(":" + SERVER + " PONG " + SERVER + " " + data[5:].decode(errors="replace").strip())
		if data.startswith(b"PRIVMSG #u"):
			log("<<", f"raw bytes: {data!r}")
			try:
				text = data.decode("utf-8")
			except UnicodeDecodeError:
				result(False, f"the client sent non-UTF-8 bytes: {data!r}")
				return
			result("caf\u00e9 \u2603" in text, f"the client's line arrived as UTF-8: {text.strip()!r}")
			await client.collect(30)
			return
	result(False, "no line from the client")


async def scenario_whox(client):
	"""WHOX: the server advertises WHOX; after Textual joins #wx it must send
	"WHO #wx %tcuhnfar,152" within a few seconds (no plain WHO). The 354 answer
	makes bob away (G) with the real name "Bob from WHOX" and the account
	bobsaccount, and carl here without an account."""
	nick = client.nickname
	await client.send(f":{SERVER} 005 {nick} WHOX :are supported by this server")
	await client.send(f":{nick}!user@client.textual.test JOIN #wx")
	await client.send(f":{SERVER} 353 {nick} = #wx :@{nick} bob carl")
	await client.send(f":{SERVER} 366 {nick} #wx :End of /NAMES list.")

	requested = None
	end = time.monotonic() + 20
	while time.monotonic() < end and requested is None:
		try:
			line = await asyncio.wait_for(client.read_line(), 1)
		except asyncio.TimeoutError:
			continue
		if line is None:
			break
		if line.upper().startswith("PING"):
			await client.send(f":{SERVER} PONG {SERVER} {line[5:]}")
		elif line.upper().startswith("WHO "):
			requested = line

	if requested == "WHO #wx %tcuhnfar,152":
		await client.send(f":{SERVER} 354 {nick} 152 #wx ~bob friend.test bob G bobsaccount :Bob from WHOX")
		await client.send(f":{SERVER} 354 {nick} 152 #wx ~carl friend.test carl H 0 :Carl from WHOX")
		await client.send(f":{SERVER} 354 {nick} 152 #wx ~u client.textual.test {nick} H@ 0 :Textual User")
		await client.send(f":{SERVER} 315 {nick} #wx :End of /WHO list.")

	result(requested == "WHO #wx %tcuhnfar,152", f"request after the join: {requested!r}")
	await client.collect(120)


async def scenario_styles(client):
	"""A showcase of every kind of line for checking the styles: #styles gets yesterday's
	lines (a date change, through server-time), then messages from several people, a
	mention of you, formatting and colours, an action, notices, joins, parts, quits,
	nickname, mode and topic changes, a kick, a long line, links and an image link
	(turn on inline media to see it), and alice sends you a private message. In the Chat
	display, alice's, dave_'s and eve's lines close together share one name. Type a few
	lines of your own too. Stays connected (Ctrl-C to stop)."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname
	channel = "#styles"

	def at(minutes_ago):
		stamp = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=minutes_ago)
		return "@time=" + stamp.strftime("%Y-%m-%dT%H:%M:%S.000Z") + " "

	await client.send(f":{me}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 332 {me} {channel} :Style showcase \x02bold\x02 \x034red\x03 and a link https://www.textualapp.com")
	await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice +bob carl dave_ eve")
	await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")
	await client.collect(1)

	lines = [
		(1500, ":alice!a@alice.test PRIVMSG #styles :This line is from yesterday (date change below)"),
		(1440, ":bob!b@bob.test PRIVMSG #styles :Still yesterday"),
		(30, ":alice!a@alice.test PRIVMSG #styles :Good morning, everyone"),
		(29, ":alice!a@alice.test PRIVMSG #styles :A second line from alice right after the first"),
		(28, ":bob!b@bob.test PRIVMSG #styles :Morning! Different nicknames get different colours"),
		(27, f":carl!c@carl.test PRIVMSG #styles :{me}: this line mentions you and should be a highlight"),
		(26, ":dave_!d@dave.test PRIVMSG #styles :\x02bold\x02 \x1ditalic\x1d \x1funderline\x1f \x1estrikethrough\x1e \x11monospace\x11 \x16reverse\x16 \x0fplain"),
		(25, ":dave_!d@dave.test PRIVMSG #styles :\x034red \x033green \x0312blue \x038,1yellow on black\x03 \x0400FF88hex colour\x0f done"),
		(25, ":dave_!d@dave.test PRIVMSG #styles :Palette: " + " ".join(f"\x03{n:02d}{n}\x03" for n in range(16))),
		(24, ":eve!e@eve.test PRIVMSG #styles :\x01ACTION waves at the channel\x01"),
		(23, ":ChanServ!services@services.textual.test NOTICE #styles :A notice to the channel"),
		(22, ":frank!f@frank.test JOIN #styles"),
		(21, ":frank!f@frank.test PART #styles :Leaving with a reason"),
		(20, ":grace!g@grace.test JOIN #styles"),
		(19, ":grace!g@grace.test QUIT :Quit: see you later"),
		(18, ":bob!b@bob.test NICK :robert"),
		(17, ":alice!a@alice.test MODE #styles +v carl"),
		(16, ":alice!a@alice.test MODE #styles +b *!*@spam.test"),
		(15, ":alice!a@alice.test TOPIC #styles :A new topic with \x1ditalics\x1d"),
		(14, ":heidi!h@heidi.test JOIN #styles"),
		(13, ":alice!a@alice.test KICK #styles heidi :Kicked with a reason"),
		(12, ":carl!c@carl.test PRIVMSG #styles :" + " ".join(["A long line that has to wrap across several rows of the chat view to show how the style handles it."] * 4)),
		(11, ":robert!b@bob.test PRIVMSG #styles :Links: https://www.textualapp.com and #styles and ircs://irc.libera.chat/#textual"),
		(10, ":eve!e@eve.test PRIVMSG #styles :An image link: https://www.textualapp.com/textual-light.jpg"),
		(9, ":eve!e@eve.test PRIVMSG #styles :Emoji and other scripts: 🎉 ✓ 日本語 русский العربية"),
		(3, ":eve!e@eve.test PRIVMSG #styles :Six minutes after my last line, so the Chat display shows my name again"),
	]

	for minutes_ago, line in lines:
		await client.send(at(minutes_ago) + line)

	await client.send(f":alice!a@alice.test PRIVMSG {me} :A private message from alice")
	await client.send(f":alice!a@alice.test NOTICE {me} :A private notice from alice")

	while await client.collect(3600):
		pass


async def scenario_busy_events(client):
	"""A busy channel that only has joins and quits: #busy gets five messages,
	then 600 joins and quits, which fold into one summary line. The messages
	must stay in the view, and after a restart its history must load until they
	show (or 1,000 lines are in). Say "more" for another 600, "msg" for a
	message. Runs until stopped."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname
	channel = "#busy"
	counter = [0]

	async def events(count):
		for _ in range(count // 2):
			counter[0] += 1
			nick = f"guest{counter[0]:04d}"
			await client.send(f":{nick}!g@guest.test JOIN {channel}")
			await client.send(f":{nick}!g@guest.test QUIT :Quit: bye")

	await client.send(f":{me}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {me} = {channel} :{me} alice")
	await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	for number in range(1, 6):
		await client.send(f":alice!a@alice.test PRIVMSG {channel} :message {number} before the events")

	await events(600)

	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			if command.upper() != "PRIVMSG":
				continue
			if rest.endswith(" :more"):
				await events(600)
			elif rest.endswith(" :msg"):
				await client.send(f":alice!a@alice.test PRIVMSG {channel} :a message after the events")
		seen = len(client.received)


async def scenario_collapse(client):
	"""Joins, parts, quits and nickname changes for checking how runs of them collapse:
	#collapse gets a few minutes of lines first (two runs, a single join, a kick between
	events), then live events every two seconds that join the run at the bottom, a
	message, and a run that ends the scenario. Stays connected (Ctrl-C to stop)."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname
	channel = "#collapse"

	def at(minutes_ago):
		stamp = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=minutes_ago)
		return "@time=" + stamp.strftime("%Y-%m-%dT%H:%M:%S.000Z") + " "

	await client.send(f":{me}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob")
	await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")
	await client.collect(1)

	lines = [
		(10, ":alice!a@alice.test PRIVMSG #collapse :Three joins and a quit follow: one summary line"),
		(9, ":carl!c@carl.test JOIN #collapse"),
		(9, ":dave!d@dave.test JOIN #collapse"),
		(9, ":erin!e@erin.test JOIN #collapse"),
		(8, ":carl!c@carl.test QUIT :Quit: bye"),
		(7, ":bob!b@bob.test PRIVMSG #collapse :A single join follows: shown as it is"),
		(7, ":frank!f@frank.test JOIN #collapse"),
		(6, ":alice!a@alice.test PRIVMSG #collapse :A nickname change, a part and a join, then a kick between two joins"),
		(6, ":dave!d@dave.test NICK :david"),
		(6, ":erin!e@erin.test PART #collapse :Leaving"),
		(5, ":gina!g@gina.test JOIN #collapse"),
		(5, ":hank!h@hank.test JOIN #collapse"),
		(5, ":alice!a@alice.test KICK #collapse hank :No"),
		(5, ":ivan!i@ivan.test JOIN #collapse"),
		(5, ":bob!b@bob.test PRIVMSG #collapse :A join and a nickname change: named, as up to three events are"),
		(5, ":olga!o@olga.test JOIN #collapse"),
		(5, ":olga!o@olga.test NICK :olga_"),
		(4, ":bob!b@bob.test PRIVMSG #collapse :Live events follow every two seconds"),
	]

	for minutes_ago, line in lines:
		await client.send(at(minutes_ago) + line)

	live = [
		":jane!j@jane.test JOIN #collapse",
		":kyle!k@kyle.test JOIN #collapse",
		":jane!j@jane.test QUIT :Ping timeout",
		":kyle!k@kyle.test NICK :kyle_",
		":alice!a@alice.test PRIVMSG #collapse :A message ends that run",
		":lena!l@lena.test JOIN #collapse",
		":mike!m@mike.test JOIN #collapse",
		":nora!n@nora.test JOIN #collapse",
	]

	for line in live:
		await asyncio.sleep(2)
		await client.send(line)

	while await client.collect(3600):
		pass


async def scenario_query_info(client):
	"""Private messages show the channels you share in their topic bar:
	you are in #one and #two; alice (in both) and bob (in neither) message you.
	Then, ten seconds apart: alice leaves #two (struck through), bob joins #one,
	alice comes back to #two, changes nickname to alicia, and quits (all
	struck through). A query you open yourself (/query dave) has the bar too.
	Stays connected (Ctrl-C to stop)."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	for channel, members in (("#one", f"{me} @alice dave"), ("#two", f"{me} alice carol")):
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{members}")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	await client.collect(2)

	await client.send(f":alice!a@alice.test PRIVMSG {me} :Hi, we share two channels")
	await client.send(f":bob!b@bob.test PRIVMSG {me} :Hello from someone you share no channels with")

	# Then, ten seconds apart, the bars follow along
	changes = [
		":alice!a@alice.test PART #two :brb",  # alice: #two struck through
		":bob!b@bob.test JOIN #one",  # bob: #one
		":alice!a@alice.test JOIN #two",  # alice: #two back
		":alice!a@alice.test NICK :alicia",  # the query becomes alicia, the bar stays
		":alicia!a@alice.test QUIT :Quit: bye",  # alicia: both struck through
	]

	for line in changes:
		await asyncio.sleep(10)
		await client.send(line)

	while await client.collect(3600):
		pass


async def scenario_query_scroll(client):
	"""A private message longer than the window, with the bar of shared channels:
	alice (in #one with you) sends 60 lines. Selecting the query, or going back to
	it from #one, shows its last line at the bottom. Stays connected."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #one")
	await client.send(f":{SERVER} 353 {me} = #one :{me} @alice dave")
	await client.send(f":{SERVER} 366 {me} #one :End of /NAMES list.")

	await client.collect(2)

	for number in range(60):
		await client.send(f":alice!a@alice.test PRIVMSG {me} :query line {number}")

	await client.send(f":alice!a@alice.test PRIVMSG {me} :the last line")

	while await client.collect(3600):
		pass


async def scenario_scrollback(client):
	"""A busy channel's scrollback to scroll back through: #scrollback gets two
	days of lines, 2400 numbered messages ("message 0001" is the oldest) with runs
	of joins and quits between them, then half a day of joins, quits and members
	going away and back (12000 lines, the away lines hidden by default) with
	40 "night message"s, then a join or a quit every two seconds. Scrolling up
	goes back steadily to message 0001: the view doesn't jump, flicker or stop
	at the top while earlier lines load, and "Loading earlier messages…"
	doesn't stay. Scrolling back down reaches the present without landing at a
	bottom that shows Jump to Present. With joins, parts and quits hidden too,
	the same. Stays connected (Ctrl-C to stop)."""
	if not await client.register_with_capabilities("server-time away-notify"):
		return

	me = client.nickname
	channel = "#scrollback"
	nicknames = ["alice", "bob", "carol", "dave"]

	await client.send(f":{me}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {me} = {channel} :{me} @{' '.join(nicknames)}")
	await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")
	await client.collect(1)

	count = 2400
	start = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=2)
	spacing = datetime.timedelta(hours=36) / count

	for number in range(1, (count + 1)):
		stamp = "@time=" + (start + (spacing * number)).strftime("%Y-%m-%dT%H:%M:%S.000Z") + " "
		nickname = nicknames[number % len(nicknames)]

		await client.send(f"{stamp}:{nickname}!{nickname[0]}@{nickname}.test PRIVMSG {channel} :message {number:04d}")

		# A run of one to four people joining and quitting after every third message
		if number % 3 == 0:
			for guest in range((number % 4) + 1):
				await client.send(f"{stamp}:guest{number}x{guest}!g@guest.test JOIN {channel}")
				await client.send(f"{stamp}:guest{number}x{guest}!g@guest.test QUIT :Ping timeout: 240 seconds")

		if number % 200 == 0:
			await client.collect(0.2)

	# The last half day is a quiet channel overnight: joins, quits and members
	# going away and coming back, with a message every 300 lines ("night
	# message 01" to "40"). Two in three lines are away lines, which Settings
	# hides by default; with joins and quits hidden too, thousands of lines
	# show less than a screen
	quiet = 2000
	quiet_spacing = datetime.timedelta(hours=12) / quiet

	for guest in range(1, (quiet + 1)):
		stamp = "@time=" + (start + (spacing * count) + (quiet_spacing * guest)).strftime("%Y-%m-%dT%H:%M:%S.000Z") + " "

		await client.send(f"{stamp}:night{guest}!n@night.test JOIN {channel}")
		await client.send(f"{stamp}:night{guest}!n@night.test QUIT :Ping timeout: 240 seconds")

		for nickname in nicknames[(guest % 2)::2]:
			await client.send(f"{stamp}:{nickname}!{nickname[0]}@{nickname}.test AWAY :Auto away")
			await client.send(f"{stamp}:{nickname}!{nickname[0]}@{nickname}.test AWAY")

		if guest % 50 == 0:
			nickname = nicknames[(guest // 50) % len(nicknames)]

			await client.send(f"{stamp}:{nickname}!{nickname[0]}@{nickname}.test PRIVMSG {channel} :night message {(guest // 50):02d}")

		if guest % 100 == 0:
			await client.collect(0.2)

	check(f"Scroll up in {channel}: through the joins and quits, then on to message 0001, without jumps, flicker or stops")

	live = 0

	while await client.collect(2):
		live += 1

		if live % 2:
			await client.send(f":live{live}!l@live.test JOIN {channel}")
		else:
			await client.send(f":live{live - 1}!l@live.test QUIT :Quit: bye")


async def scenario_media(client):
	"""Real links for inline media (turn previews on; the VM needs internet):
	#media gets a JPEG, a PNG, a WebP, an image behind a redirect, a plain-HTTP
	image (never previewed), an MP4 video (first frame until played), an Imgur
	clip (plays like a GIF), an xkcd comic, and cards for YouTube, Vimeo,
	Dailymotion and X. Stays connected (Ctrl-C to stop)."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname
	channel = "#media"

	await client.send(f":{me}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob")
	await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")
	await client.collect(1)

	links = [
		("alice", "JPEG: https://www.textualapp.com/textual-light.jpg"),
		("bob", "PNG with transparency: https://upload.wikimedia.org/wikipedia/commons/4/47/PNG_transparency_demonstration_1.png"),
		("alice", "WebP: https://www.gstatic.com/webp/gallery/1.webp"),
		("bob", "Behind a redirect: https://picsum.photos/600/400.jpg"),
		("alice", "Plain HTTP, never previewed: http://www.gstatic.com/webp/gallery/2.webp"),
		("bob", "Video, first frame until played: https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/360/Big_Buck_Bunny_360_10s_1MB.mp4"),
		("alice", "Clip, plays like a GIF: https://i.imgur.com/A61SaA1.gifv"),
		("bob", "xkcd: https://xkcd.com/927/"),
		("alice", "YouTube: https://www.youtube.com/watch?v=dQw4w9WgXcQ"),
		("bob", "YouTube short link with a start time: https://youtu.be/jNQXAC9IVRw?t=5"),
		("alice", "Vimeo: https://vimeo.com/76979871"),
		("bob", "Dailymotion: https://www.dailymotion.com/video/xbmufdm"),
		("alice", "X post: https://x.com/jack/status/20"),
		("bob", "Same on twitter.com: https://twitter.com/jack/status/20"),
	]

	for sender, text in links:
		await client.send(f":{sender}!{sender[0]}@{sender}.test PRIVMSG {channel} :{text}")
		await asyncio.sleep(0.5)

	while await client.collect(3600):
		pass


async def scenario_services(client):
	"""Preview cards for the newer services (turn previews on; the VM
	needs internet): #services gets GitHub (repository, issue, pull request,
	commit), Reddit, Wikipedia (English, German, mobile), Bluesky, Spotify,
	SoundCloud, Bandcamp and Giphy links. Stays connected (Ctrl-C to stop)."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname
	channel = "#services"

	await client.send(f":{me}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob")
	await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")
	await client.collect(1)

	links = [
		("alice", "GitHub repository: https://github.com/Codeux-Software/Textual"),
		("bob", "GitHub issue: https://github.com/Codeux-Software/Textual/issues/1"),
		("alice", "GitHub pull request: https://github.com/apple/swift/pull/1"),
		("bob", "GitHub commit: https://github.com/torvalds/linux/commit/1da177e4c3f41524e886b7f1b8a0c1fc7321cac2"),
		("alice", "Reddit: https://www.reddit.com/r/IAmA/comments/z1c9z/i_am_barack_obama_president_of_the_united_states/"),
		("bob", "Wikipedia: https://en.wikipedia.org/wiki/Internet_Relay_Chat"),
		("alice", "Wikipedia in German, mobile site: https://de.m.wikipedia.org/wiki/Internet_Relay_Chat"),
		("bob", "Bluesky: https://bsky.app/profile/bsky.app/post/3l6oveex3ii2l"),
		("alice", "Spotify: https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT"),
		("bob", "SoundCloud: https://soundcloud.com/forss/flickermood"),
		("alice", "Bandcamp: https://radiohead.bandcamp.com/album/in-rainbows"),
		("bob", "Giphy: https://giphy.com/gifs/bentuber-3o7aCSPqXE5C6T8tBC"),
	]

	for sender, text in links:
		await client.send(f":{sender}!{sender[0]}@{sender}.test PRIVMSG {channel} :{text}")
		await asyncio.sleep(0.5)

	while await client.collect(3600):
		pass


async def scenario_pages(client):
	"""Web page cards and audio (turn previews on; the VM needs
	internet): #pages gets pages with Open Graph tags, one with only a title,
	a GitHub page no GitHub card covers, an image link without an extension,
	MP3 and Ogg audio, a PDF and a plain HTTP page (both stay links). Stays
	connected (Ctrl-C to stop)."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname
	channel = "#pages"

	await client.send(f":{me}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob")
	await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")
	await client.collect(1)

	links = [
		("alice", "Open Graph page: https://developer.mozilla.org/en-US/docs/Web/HTML"),
		("bob", "Another: https://www.apple.com/macos/"),
		("alice", "Libera: https://libera.chat/"),
		("bob", "Only a title: https://example.com/"),
		("alice", "A GitHub page without its own card: https://github.com/features/actions"),
		("bob", "An image without an extension: https://picsum.photos/id/237/600/400"),
		("alice", "MP3: https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3"),
		("bob", "Ogg: https://upload.wikimedia.org/wikipedia/commons/c/c8/Example.ogg"),
		("alice", "A PDF stays a link: https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf"),
		("bob", "Plain HTTP stays a link: http://neverssl.com/"),
	]

	for sender, text in links:
		await client.send(f":{sender}!{sender[0]}@{sender}.test PRIVMSG {channel} :{text}")
		await asyncio.sleep(0.5)

	while await client.collect(3600):
		pass


async def scenario_previews(client):
	"""One of every kind of preview (turn previews on; the VM needs internet):
	#previews gets images, video, clips, audio, every service card, a web page
	card, a title-only page and links that stay links. Stays connected."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname
	channel = "#previews"

	await client.send(f":{me}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob")
	await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")
	await client.collect(1)

	links = [
		("alice", "Image (JPEG): https://www.textualapp.com/textual-light.jpg"),
		("bob", "Image (PNG, transparent): https://upload.wikimedia.org/wikipedia/commons/4/47/PNG_transparency_demonstration_1.png"),
		("alice", "Image (WebP): https://www.gstatic.com/webp/gallery/1.webp"),
		("bob", "Image without an extension: https://picsum.photos/id/237/600/400"),
		("alice", "Video (MP4): https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/360/Big_Buck_Bunny_360_10s_1MB.mp4"),
		("bob", "Clip (Imgur): https://i.imgur.com/A61SaA1.gifv"),
		("alice", "Clip (Giphy): https://giphy.com/gifs/bentuber-3o7aCSPqXE5C6T8tBC"),
		("bob", "Audio (MP3): https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3"),
		("alice", "Audio (Ogg): https://upload.wikimedia.org/wikipedia/commons/c/c8/Example.ogg"),
		("bob", "xkcd: https://xkcd.com/927/"),
		("alice", "YouTube: https://www.youtube.com/watch?v=jNQXAC9IVRw"),
		("bob", "Vimeo: https://vimeo.com/76979871"),
		("alice", "Dailymotion: https://www.dailymotion.com/video/xbmufdm"),
		("bob", "X: https://x.com/jack/status/20"),
		("alice", "Bluesky: https://bsky.app/profile/bsky.app/post/3l6oveex3ii2l"),
		("bob", "Reddit: https://www.reddit.com/r/IAmA/comments/z1c9z/i_am_barack_obama_president_of_the_united_states/"),
		("alice", "GitHub repository: https://github.com/blendbyte/Textual"),
		("bob", "GitHub pull request: https://github.com/apple/swift/pull/1"),
		("alice", "Wikipedia: https://en.wikipedia.org/wiki/Internet_Relay_Chat"),
		("bob", "Spotify: https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT"),
		("alice", "SoundCloud: https://soundcloud.com/forss/flickermood"),
		("bob", "Bandcamp: https://radiohead.bandcamp.com/album/in-rainbows"),
		("alice", "Any web page: https://developer.mozilla.org/en-US/docs/Web/HTML"),
		("bob", "A page with only a title: https://example.com/"),
		("alice", "Stays a link (PDF): https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf"),
		("bob", "Stays a link (plain HTTP): http://neverssl.com/"),
	]

	for sender, text in links:
		await client.send(f":{sender}!{sender[0]}@{sender}.test PRIVMSG {channel} :{text}")
		await asyncio.sleep(0.5)

	while await client.collect(3600):
		pass


async def scenario_previews_short(client):
	"""A few kinds of preview for comparing styles (turn previews on; the VM
	needs internet): an image, a clip, audio, xkcd, a video card and a page
	card in #previews. Stays connected."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname
	channel = "#previews"

	await client.send(f":{me}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob")
	await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")
	await client.collect(1)

	links = [
		("alice", "Image: https://picsum.photos/id/237/600/400"),
		("bob", "Audio: https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3"),
		("alice", "xkcd: https://xkcd.com/927/"),
		("bob", "Video card: https://www.youtube.com/watch?v=jNQXAC9IVRw"),
		("alice", "Page card: https://en.wikipedia.org/wiki/Internet_Relay_Chat"),
	]

	for sender, text in links:
		await client.send(f":{sender}!{sender[0]}@{sender}.test PRIVMSG {channel} :{text}")
		await asyncio.sleep(0.5)

	while await client.collect(3600):
		pass


async def scenario_drafts(client):
	"""Drafts per channel: #one and #two, a private message from alice
	and typing notifications allowed (message-tags), so the log shows the
	client's +typing TAGMSGs (vm-dev scripted log). Stays connected."""
	if not await client.register_with_capabilities("server-time message-tags"):
		return

	me = client.nickname

	for channel in ("#one", "#two"):
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	await client.collect(1)

	await client.send(f":alice!a@alice.test PRIVMSG {me} :hi, a private message")

	while await client.collect(3600):
		pass


async def scenario_mute(client):
	"""One-click mute: #one and #two. Saying "go" anywhere makes the server
	wait 5 seconds (time to switch to another app), then bob talks in #one and
	#two, alice mentions the client in #one and carol sends a private message.
	Stays connected."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	for channel in ("#one", "#two"):
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob carol")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	round = 0
	seen = 0

	while await client.collect(1):
		said = [line for line in client.received[seen:] if line.upper().startswith("PRIVMSG ") and line.endswith(" :go")]
		seen = len(client.received)

		if not said:
			continue

		if not await client.collect(5):
			return

		seen = len(client.received)
		round += 1

		await client.send(f":bob!b@bob.test PRIVMSG #one :plain message {round} in #one")
		await client.send(f":bob!b@bob.test PRIVMSG #two :plain message {round} in #two")
		await client.send(f":alice!a@alice.test PRIVMSG #one :{me}: highlight {round} in #one")
		await client.send(f":carol!c@carol.test PRIVMSG {me} :private message {round} from carol")


async def scenario_sorting(client):
	"""Per-channel formatting and a channel list kept sorted: the server
	joins #zulu, #alpha and #mike in that order, coloured lines arrive in #alpha
	and #mike, and zoe and bob send private messages. Saying "go" anywhere:
	zoe becomes abby, the server joins #bravo, and #alpha, #mike and #bravo get
	another coloured line. Stays connected."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	async def join(channel):
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob zoe")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	def coloured(channel, round):
		return f":alice!a@alice.test PRIVMSG {channel} :\x02bold\x02 \x034red\x03 \x0312blue\x03 \x1ditalic\x1d line {round} in {channel}"

	for channel in ("#zulu", "#alpha", "#mike"):
		await join(channel)

	await client.collect(1)

	for channel in ("#alpha", "#mike"):
		await client.send(coloured(channel, 1))

	await client.send(f":zoe!z@zoe.test PRIVMSG {me} :hi from zoe")
	await client.send(f":bob!b@bob.test PRIVMSG {me} :hi from bob")

	round = 1
	seen = 0

	while await client.collect(1):
		said = [line for line in client.received[seen:] if line.upper().startswith("PRIVMSG ") and line.endswith(" :go")]
		seen = len(client.received)

		if not said:
			continue

		round += 1

		if round == 2:
			await client.send(":zoe!z@zoe.test NICK :abby")
			await join("#bravo")

		for channel in ("#alpha", "#mike", "#bravo"):
			await client.send(coloured(channel, round))


async def scenario_events(client):
	"""Event messages per kind: #events with alice, bob, carol, dave and erin,
	away-notify on. Saying "go" anywhere sends one of each kind: joins, a part, a
	quit, a nickname change, two people away and back, a mode
	change, a topic change and a kick, then a message; "go" again repeats it
	(new joiners each time). Stays connected."""
	if not await client.register_with_capabilities("server-time away-notify"):
		return

	me = client.nickname
	channel = "#events"

	await client.send(f":{me}!user@client.textual.test JOIN {channel}")
	await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob carol dave erin")
	await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	round = 0
	seen = 0

	while await client.collect(1):
		said = [line for line in client.received[seen:] if line.upper().startswith("PRIVMSG ") and line.endswith(" :go")]
		seen = len(client.received)

		if not said:
			continue

		round += 1

		for line in [
			f":frank{round}!f@frank.test JOIN {channel}",
			f":gina{round}!g@gina.test JOIN {channel}",
			f":carol!c@carol.test PART {channel} :bye",
			f":dave!d@dave.test QUIT :gone",
			f":erin!e@erin.test NICK :erin{round}",
			f":alice!a@alice.test AWAY :lunch",
			f":bob!b@bob.test AWAY :brb",
			f":alice!a@alice.test AWAY",
			f":alice!a@alice.test MODE {channel} +v frank{round}",
			f":alice!a@alice.test TOPIC {channel} :Topic number {round}",
			f":alice!a@alice.test KICK {channel} gina{round} :out",
			f":alice!a@alice.test PRIVMSG {channel} :a real message, round {round}",
			f":bob!b@bob.test AWAY",
			f":carol!c@carol.test JOIN {channel}",
			f":dave!d@dave.test JOIN {channel}",
		]:
			await client.send(line)


async def scenario_labels(client):
	"""labeled-response: #one and #two, batch and labeled-response offered.
	Labeled commands are answered 3 seconds late, so the window can be changed
	in between: WHOIS (a labeled batch), WHO and NAMES (batches, the old Hidden
	Responses), VERSION (one labeled line), JOIN (at once: the join and its
	NAMES list, which aren't printed raw), anything else ACK. Stays connected."""
	if not await client.register_with_capabilities("batch labeled-response server-time"):
		return

	me = client.nickname

	for channel in ("#one", "#two"):
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	batches = 0

	async def answer(label, lines, delay):
		nonlocal batches
		await asyncio.sleep(delay)
		if len(lines) == 1:
			await client.send(f"@label={label} {lines[0]}")
			return
		batches += 1
		token = f"lr{batches}"
		await client.send(f"@label={label} :{SERVER} BATCH +{token} labeled-response")
		for line in lines:
			await client.send(f"@batch={token} {line}")
		await client.send(f":{SERVER} BATCH -{token}")

	seen = 0

	while await client.collect(0.5):
		for line in client.received[seen:]:
			if not line.startswith("@"):
				continue
			tags, _, rest = line.partition(" ")
			label = dict(tag.split("=", 1) for tag in tags[1:].split(";") if "=" in tag).get("label")
			if not label:
				continue
			command, _, params = rest.partition(" ")
			command = command.upper()
			target = params.split(" ")[0].lstrip(":")

			if command == "WHOIS":
				lines = [f":{SERVER} 311 {me} {target} {target[0]} {target}.test * :{target.capitalize()} Example",
						 f":{SERVER} 312 {me} {target} {SERVER} :Scripted test server",
						 f":{SERVER} 318 {me} {target} :End of /WHOIS list."]
				asyncio.create_task(answer(label, lines, 3))
			elif command == "WHO":
				lines = [f":{SERVER} 352 {me} {target} a alice.test {SERVER} alice H@ :0 Alice",
						 f":{SERVER} 352 {me} {target} b bob.test {SERVER} bob H :0 Bob",
						 f":{SERVER} 315 {me} {target} :End of /WHO list."]
				asyncio.create_task(answer(label, lines, 3))
			elif command == "NAMES":
				lines = [f":{SERVER} 353 {me} = {target} :{me} @alice bob",
						 f":{SERVER} 366 {me} {target} :End of /NAMES list."]
				asyncio.create_task(answer(label, lines, 3))
			elif command == "VERSION":
				asyncio.create_task(answer(label, [f":{SERVER} 351 {me} scripted-1.0 {SERVER} :Scripted test server"], 3))
			elif command == "JOIN":
				lines = [f":{me}!user@client.textual.test JOIN {target}",
						 f":{SERVER} 353 {me} = {target} :{me} carol",
						 f":{SERVER} 366 {me} {target} :End of /NAMES list."]
				asyncio.create_task(answer(label, lines, 0))
			else:
				asyncio.create_task(answer(label, [f":{SERVER} ACK"], 0))
		seen = len(client.received)


async def scenario_multiline(client):
	"""draft/multiline: #one and #two with batch, labeled-response,
	echo-message and draft/multiline (max-bytes=4096, max-lines=10) offered.
	The client's multiline batches are echoed as batches; alice sends a
	multi-line message with a joined piece. "go" in #one repeats alice's.
	Stays connected."""
	if not await client.register_with_capabilities("batch echo-message server-time draft/multiline=max-bytes=4096,max-lines=10"):
		return

	me = client.nickname

	for channel in ("#one", "#two"):
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	count = 0

	async def alice_multiline():
		nonlocal count
		count += 1
		await client.send(f"@msgid=alice{count} :alice!a@alice.test BATCH +a{count} draft/multiline #one")
		await client.send(f"@batch=a{count} :alice!a@alice.test PRIVMSG #one :Here is a list:")
		await client.send(f"@batch=a{count} :alice!a@alice.test PRIVMSG #one :- first item")
		await client.send(f"@batch=a{count} :alice!a@alice.test PRIVMSG #one :- second item, which is long and ")
		await client.send(f"@batch=a{count};draft/multiline-concat :alice!a@alice.test PRIVMSG #one :continues on the same line")
		await client.send(f"@batch=a{count} :alice!a@alice.test PRIVMSG #one :")
		await client.send(f"@batch=a{count} :alice!a@alice.test PRIVMSG #one :That's all, {me}.")
		await client.send(f":alice!a@alice.test BATCH -a{count}")

	await client.collect(1)
	await alice_multiline()

	open_batches = {}
	seen = 0

	while await client.collect(0.5):
		for line in client.received[seen:]:
			tags = ""
			rest = line
			if line.startswith("@"):
				tags, _, rest = line.partition(" ")
			parts = rest.split(" ")
			command = parts[0].upper() if parts else ""
			tagdict = dict((t.split("=", 1) + [""])[:2] for t in tags[1:].split(";")) if tags else {}

			if command == "BATCH" and parts[1].startswith("+") and len(parts) > 3 and parts[2] == "draft/multiline":
				open_batches[parts[1][1:]] = {"target": parts[3], "lines": [], "label": tagdict.get("label")}
			elif command == "BATCH" and parts[1].startswith("-"):
				batch = open_batches.pop(parts[1][1:], None)
				if batch:
					count += 1
					label = f"label={batch['label']};" if batch["label"] else ""
					await client.send(f"@{label}msgid=me{count} :{me}!user@client.textual.test BATCH +e{count} draft/multiline {batch['target']}")
					for btags, bline in batch["lines"]:
						await client.send(f"@batch=e{count}{btags} :{me}!user@client.textual.test {bline}")
					await client.send(f":{SERVER} BATCH -e{count}")
			elif "batch" in tagdict and tagdict["batch"] in open_batches:
				concat = ";draft/multiline-concat" if "draft/multiline-concat" in tagdict else ""
				open_batches[tagdict["batch"]]["lines"].append((concat, rest))
			elif command == "PRIVMSG" and rest.endswith(" :go"):
				await alice_multiline()
			elif command in ("PRIVMSG", "NOTICE"):
				await client.send(f":{me}!user@client.textual.test {rest}")
		seen = len(client.received)


async def scenario_bots(client):
	"""Bot mode, netsplit/netjoin and channel-context: BOT=B, message-tags
	and batch. #one with helpbot (a bot: WHO flag B, bot tag), alice and 6 others.
	"go" anywhere: helpbot talks in #one (bot tag) and answers privately with
	+channel-context=#one; a stranger not in #one sends a private message claiming
	#one (shown as a query); a netsplit batch takes 6 people, a netjoin brings 4
	back. Stays connected."""
	if not await client.register_with_capabilities("batch message-tags server-time"):
		return

	me = client.nickname
	others = ["user1", "user2", "user3", "user4", "user5", "user6"]

	await client.send(f":{SERVER} 005 {me} BOT=B WHOX EXTBAN=$,ARar ACCOUNTEXTBAN=R :are supported by this server")
	await client.send(f":{me}!user@client.textual.test JOIN #one")
	await client.send(f":{SERVER} 353 {me} = #one :{me} @alice helpbot " + " ".join(others))
	await client.send(f":{SERVER} 366 {me} #one :End of /NAMES list.")

	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			if command.upper() == "WHO" and rest.startswith("#one"):
				token = "0"
				if "%" in rest and "," in rest:
					token = rest.rsplit(",", 1)[1]
				for nick, flags, account in [("alice", "H@", "alice"), ("helpbot", "HB", "helpbot")] + [(o, "H", "0") for o in others] + [(me, "H", "0")]:
					await client.send(f":{SERVER} 354 {me} {token} #one {nick} {nick}.test {nick} {flags} {account} :{nick.capitalize()}")
				await client.send(f":{SERVER} 315 {me} #one :End of /WHO list.")
			elif command.upper() == "PRIVMSG" and rest.endswith(" :go"):
				await client.send(f"@bot :helpbot!h@helpbot.test PRIVMSG #one :Type !help for the list of commands.")
				await client.send(f"@bot;+channel-context=#one :helpbot!h@helpbot.test NOTICE {me} :Commands: !help, !rules, !seen <nick>")
				await client.send(f"@+channel-context=#one :stranger!s@stranger.test PRIVMSG {me} :I am not in #one but say I am")
				await client.send(f":{SERVER} BATCH +ns1 netsplit irc1.test irc2.test")
				for o in others:
					await client.send(f"@batch=ns1 :{o}!{o[0]}@{o}.test QUIT :irc1.test irc2.test")
				await client.send(f":{SERVER} BATCH -ns1")
				await asyncio.sleep(2)
				await client.send(f":{SERVER} BATCH +nj1 netjoin irc1.test irc2.test")
				for o in others[:4]:
					await client.send(f"@batch=nj1 :{o}!{o[0]}@{o}.test JOIN #one")
				await client.send(f":{SERVER} BATCH -nj1")
		seen = len(client.received)


async def scenario_register(client):
	"""Account registration: draft/account-registration with
	email-required and custom-account-name, standard-replies. REGISTER for
	"alice" fails (ACCOUNT_EXISTS); any other account needs verification: VERIFY
	with code 123456 succeeds and logs in (900), any other code fails
	(INVALID_CODE). Stays connected."""
	if not await client.register_with_capabilities("draft/account-registration=email-required,custom-account-name standard-replies"):
		return

	me = client.nickname
	seen = 0

	while await client.collect(1):
		for line in client.received[seen:]:
			command, _, rest = line.partition(" ")
			params = rest.split(" ")
			if command.upper() == "REGISTER" and len(params) >= 3:
				account = me if params[0] == "*" else params[0]
				if account.lower() == "alice":
					await client.send(f":{SERVER} FAIL REGISTER ACCOUNT_EXISTS {account} :Account already exists")
				else:
					await client.send(f":{SERVER} REGISTER VERIFICATION_REQUIRED {account} :Account created, pending verification; a code was sent to {params[1]}")
			elif command.upper() == "VERIFY" and len(params) >= 2:
				account, code = params[0], params[1].lstrip(":")
				if code == "123456":
					await client.send(f":{SERVER} VERIFY SUCCESS {account} :Account successfully registered")
					await client.send(f":{SERVER} 900 {me} {me}!user@client.textual.test {account} :You are now logged in as {account}")
				else:
					await client.send(f":{SERVER} FAIL VERIFY INVALID_CODE {account} :Invalid verification code")
		seen = len(client.received)


async def scenario_keywords(client):
	"""Highlight keyword limits: #one and #two. Saying "go" anywhere makes
	the server wait 5 seconds (time to switch to another app), then send lines
	for keywords limited to a server, a channel and a person: "deploy" (whole
	server), "deploybot" (excluded), "release" (#one only), "build" (alice
	only). Stays connected."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	for channel in ("#one", "#two"):
		await client.send(f":{me}!user@client.textual.test JOIN {channel}")
		await client.send(f":{SERVER} 353 {me} = {channel} :{me} @alice bob")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	round = 0
	seen = 0

	while await client.collect(1):
		said = [line for line in client.received[seen:] if line.upper().startswith("PRIVMSG ") and line.endswith(" :go")]
		seen = len(client.received)

		if not said:
			continue

		if not await client.collect(5):
			return

		seen = len(client.received)
		round += 1

		await client.send(f":bob!b@bob.test PRIVMSG #one :{round}: the deploy is done (highlight)")
		await client.send(f":bob!b@bob.test PRIVMSG #one :{round}: deploybot restarted (no highlight)")
		await client.send(f":bob!b@bob.test PRIVMSG #two :{round}: release notes are out (no highlight)")
		await client.send(f":bob!b@bob.test PRIVMSG #one :{round}: release is tagged (highlight)")
		await client.send(f":alice!a@alice.test PRIVMSG #one :{round}: build failed (highlight, own sound)")
		await client.send(f":bob!b@bob.test PRIVMSG #one :{round}: build passed (no highlight)")


async def scenario_mass(client):
	"""Mass highlights: #one with alice, bob, carol, dave, eve and
	frank. Saying "go" anywhere makes the server wait 5 seconds (time to switch
	to another app), then send a line naming the client and 3 others (a
	highlight), one naming the client and 4 others (5 people: not a highlight)
	and a plain mention. Stays connected."""
	if not await client.register_with_capabilities("server-time"):
		return

	me = client.nickname

	await client.send(f":{me}!user@client.textual.test JOIN #one")
	await client.send(f":{SERVER} 353 {me} = #one :{me} @alice bob carol dave eve frank")
	await client.send(f":{SERVER} 366 {me} #one :End of /NAMES list.")

	round = 0
	seen = 0

	while await client.collect(1):
		said = [line for line in client.received[seen:] if line.upper().startswith("PRIVMSG ") and line.endswith(" :go")]
		seen = len(client.received)

		if not said:
			continue

		if not await client.collect(5):
			return

		seen = len(client.received)
		round += 1

		await client.send(f":alice!a@alice.test PRIVMSG #one :{round}: {me}, bob, carol, dave: lunch? (4 people: highlight)")
		await client.send(f":frank!f@frank.test PRIVMSG #one :{round}: {me} bob carol dave eve free coins at example.test (5 people: no highlight)")
		await client.send(f":bob!b@bob.test PRIVMSG #one :{round}: {me}: are you there? (highlight)")


async def scenario_accounts(client):
	"""Account markers: account-notify, extended-join and WHOX. #acc: the
	WHOX answer has alice and carl logged in, bob and dave not. #noinfo: its
	WHO is never answered, so nothing is known there. Saying "go" anywhere:
	bob logs in, carl logs out, eve joins logged in and frank joins logged out
	(extended-join). "go2": grace joins logged in; "go3": henry (logged in) and ivy (not)
	join one after the other. Stays connected."""
	if not await client.register_with_capabilities("account-notify extended-join server-time"):
		return

	me = client.nickname

	await client.send(f":{SERVER} 005 {me} WHOX :are supported by this server")

	for channel, names in (("#acc", f"@{me} alice bob carl dave"), ("#noinfo", f"@{me} alice bob")):
		await client.send(f":{me}!user@client.textual.test JOIN {channel} * :Textual User")
		await client.send(f":{SERVER} 353 {me} = {channel} :{names}")
		await client.send(f":{SERVER} 366 {me} {channel} :End of /NAMES list.")

	accounts = {"alice": "alice", "bob": "0", "carl": "carl", "dave": "0"}

	seen = 0

	while await client.collect(1):
		lines = client.received[seen:]
		seen = len(client.received)

		for line in lines:
			if line.upper().startswith("WHO #ACC"):
				for nick, account in accounts.items():
					await client.send(f":{SERVER} 354 {me} 152 #acc ~{nick} {nick}.test {nick} H {account} :{nick.capitalize()}")
				await client.send(f":{SERVER} 354 {me} 152 #acc ~u client.textual.test {me} H@ 0 :Textual User")
				await client.send(f":{SERVER} 315 {me} #acc :End of /WHO list.")

			if line.upper().startswith("PRIVMSG ") and line.endswith(" :go"):
				accounts.update({"bob": "bob", "carl": "0", "eve": "eve", "frank": "0"})

				await client.send(":bob!~bob@bob.test ACCOUNT bob")
				await client.send(":carl!~carl@carl.test ACCOUNT *")
				await client.send(":eve!~eve@eve.test JOIN #acc eve :Eve")
				await client.send(":frank!~frank@frank.test JOIN #acc * :Frank")

			if line.upper().startswith("PRIVMSG ") and line.endswith(" :go2"):
				accounts.update({"grace": "grace"})

				await client.send(":grace!~grace@grace.test JOIN #acc grace :Grace")

			if line.upper().startswith("PRIVMSG ") and line.endswith(" :go3"):
				accounts.update({"henry": "henry", "ivy": "0"})

				await client.send(":henry!~henry@henry.test JOIN #acc henry :Henry")
				await client.send(":ivy!~ivy@ivy.test JOIN #acc * :Ivy")


async def scenario_legacy_accounts(client):
	"""Account markers on a legacy network, like QuakeNet: WHOX but no
	IRCv3 capabilities. #legacy: the WHOX answer has alice and carl logged in,
	bob not. Saying "go" anywhere: bob logs in (nothing tells the client) and
	dave joins (a plain JOIN, account unknown); both show at the next WHO,
	which Textual sends every 2 minutes. Stays connected."""
	if not await client.register_with_capabilities(""):
		return

	me = client.nickname

	await client.send(f":{SERVER} 005 {me} WHOX :are supported by this server")

	await client.send(f":{me}!user@client.textual.test JOIN #legacy")
	await client.send(f":{SERVER} 353 {me} = #legacy :@{me} alice bob carl")
	await client.send(f":{SERVER} 366 {me} #legacy :End of /NAMES list.")

	accounts = {"alice": "alice", "bob": "0", "carl": "carl"}

	seen = 0

	while await client.collect(1):
		lines = client.received[seen:]
		seen = len(client.received)

		for line in lines:
			if line.upper().startswith("WHO #LEGACY"):
				for nick, account in accounts.items():
					await client.send(f":{SERVER} 354 {me} 152 #legacy ~{nick} {nick}.test {nick} H {account} :{nick.capitalize()}")
				await client.send(f":{SERVER} 354 {me} 152 #legacy ~u client.textual.test {me} H@ 0 :Textual User")
				await client.send(f":{SERVER} 315 {me} #legacy :End of /WHO list.")

			if line.upper().startswith("PRIVMSG ") and line.endswith(" :go"):
				accounts.update({"bob": "bob", "dave": "0"})

				await client.send(":dave!~dave@dave.test JOIN #legacy")


async def scenario_silent(client):
	"""Accept the connection and never answer (not even a TLS handshake): connect
	with ircs:// or irc:// and Textual Dev must give up after 30 seconds."""
	pass


SCENARIOS = {
	"review-mentions": scenario_review_mentions,
	"review-upload-login": scenario_review_upload_login,
	"review-cap-flood": scenario_review_cap_flood,
	"review-limits": scenario_review_limits,
	"styles": scenario_styles,
	"collapse": scenario_collapse,
	"query-info": scenario_query_info,
	"media": scenario_media,
	"services": scenario_services,
	"pages": scenario_pages,
	"previews": scenario_previews,
	"previews-short": scenario_previews_short,
	"drafts": scenario_drafts,
	"sorting": scenario_sorting,
	"events": scenario_events,
	"labels": scenario_labels,
	"bots": scenario_bots,
	"network-icon": scenario_network_icon,
	"websocket": scenario_websocket,
	"replies": scenario_replies,
	"failed": scenario_failed_sends,
	"uploads": scenario_uploads,
	"uploads-sasl": scenario_uploads_sasl,
	"uploads-own": scenario_uploads_own,
	"failed-plain": scenario_failed_sends_plain,
	"failed-echo": scenario_failed_sends_echo,
	"register": scenario_register,
	"multiline": scenario_multiline,
	"mute": scenario_mute,
	"keywords": scenario_keywords,
	"mass": scenario_mass,
	"accounts": scenario_accounts,
	"legacy-accounts": scenario_legacy_accounts,
	"idle": scenario_idle,
	"review-crashes": scenario_review_crashes,
	"review-irc": scenario_review_irc,
	"review-receive": scenario_review_receive,
	"review-dcc-send": scenario_review_dcc_send,
	"review-held-batches": scenario_review_held_batches,
	"review-clock": scenario_review_clock,
	"review-voice": scenario_review_voice,
	"review-caps": scenario_review_caps,
	"review-monitor": scenario_review_monitor,
	"review-regain": scenario_review_regain,
	"review-regain-ison": scenario_review_regain_ison,
	"review-notifyme": scenario_review_notifyme,
	"review-readmarker": scenario_review_readmarker,
	"review-replies": scenario_review_replies,
	"review-match": scenario_review_match,
	"review-filters": scenario_review_filters,
	"review-eventshow": scenario_review_eventshow,
	"review-ignorechan": scenario_review_ignorechan,
	"review-kick": scenario_review_kick,
	"review-important": scenario_review_important,
	"review-translate": scenario_review_translate,
	"review-quietext": scenario_review_quietext,
	"review-quietext-insp": scenario_review_quietext_insp,
	"review-typing": scenario_review_typing,
	"review-banned": scenario_review_banned,
	"review-list": scenario_review_list,
	"review-dcc": scenario_review_dcc,
	"review-connection": scenario_review_connection,
	"silent-echo": scenario_silent_echo,
	"review-plugins": scenario_review_plugins,
	"review-input": scenario_review_input,
	"review-chat": scenario_review_chat,
	"query-scroll": scenario_query_scroll,
	"scrollback": scenario_scrollback,
	"review-view": scenario_review_view,
	"links": scenario_links,
	"nickserv-spoof": scenario_nickserv_spoof,
	"long-line": scenario_long_line,
	"ctcp-flood": scenario_ctcp_flood,
	"malformed": scenario_malformed,
	"redirect-tls": scenario_redirect_tls,
	"conn-tls": scenario_conn_tls,
	"dcc-receive": scenario_dcc_receive,
	"dcc-slow": scenario_dcc_slow,
	"list-large": scenario_list_large,
	"dcc-oversized": scenario_dcc_oversized,
	"dcc-dotfile": scenario_dcc_dotfile,
	"dcc-resume-foreign": scenario_dcc_resume_foreign,
	"dcc-resume-own": scenario_dcc_resume_own,
	"dcc-reverse-send": scenario_dcc_reverse_send,
	"fin": scenario_fin,
	"pong-priority": scenario_pong_priority,
	"znc-disconnect": scenario_znc_disconnect,
	"silent": scenario_silent,
	"cap-ls": scenario_cap_ls,
	"protocol-fixes": scenario_protocol_fixes,
	"ison-split": scenario_ison_split,
	"casemapping": scenario_casemapping,
	"channel-lookup": scenario_channel_lookup,
	"standard-replies": scenario_standard_replies,
	"sts": scenario_sts,
	"sasl-scram": scenario_sasl_scram,
	"chathistory": scenario_chathistory,
	"safety": scenario_safety,
	"many-50": scenario_many_channels,
	"many-200": scenario_many_channels,
	"backlog": scenario_backlog,
	"scrollback-hole": scenario_scrollback_hole,
	"busy-events": scenario_busy_events,
	"small-fixes": scenario_small_fixes,
	"chathistory-time": scenario_chathistory_time,
	"review-missed": scenario_review_missed,
	"event-playback": scenario_event_playback,
	"sasl-new": scenario_sasl_new,
	"utf8only": scenario_utf8only,
	"whox": scenario_whox,
	"sasl-scram-fallback": scenario_sasl_scram_fallback,
	"sasl-scram-badsig": scenario_sasl_scram_badsig,
	"sasl-scram-noproof": scenario_sasl_scram_noproof,
	"sasl-scram-badsig-success": scenario_sasl_scram_badsig_success,
	"sasl-ecdsa": scenario_sasl_ecdsa,
	"sasl-ecdsa-wrongkey": scenario_sasl_ecdsa_wrongkey,
}

# Scenarios that register the client themselves
OWN_REGISTRATION_SCENARIOS = {"review-translate", "review-important", "review-quietext", "review-quietext-insp", "review-kick", "review-ignorechan", "review-eventshow", "review-filters", "review-match", "review-caps", "review-regain", "review-regain-ison", "review-monitor", "review-notifyme", "review-readmarker", "review-replies", "review-voice", "review-banned", "review-typing", "review-clock", "review-chat", "review-held-batches", "busy-events", "review-connection", "review-receive", "safety", "scrollback-hole", "scrollback", "small-fixes", "review-mentions", "review-upload-login", "review-cap-flood", "review-limits", "uploads-own", "uploads", "uploads-sasl", "failed", "failed-plain", "failed-echo", "styles", "collapse", "query-info", "query-scroll", "media", "services", "pages", "previews", "previews-short", "drafts", "sorting", "events", "labels", "multiline", "sasl-new", "bots", "network-icon", "replies", "register", "mute", "keywords", "mass", "accounts", "legacy-accounts", "znc-disconnect", "cap-ls", "protocol-fixes", "sasl-scram", "sasl-scram-fallback", "sasl-scram-badsig", "sasl-scram-noproof", "sasl-scram-badsig-success", "review-irc", "silent-echo", "sasl-ecdsa", "sasl-ecdsa-wrongkey"}

TLS_SCENARIOS = {"redirect-tls", "conn-tls"}


async def run_many_channels_scenario(port, count):
	"""Measurements: the client is put in #c1 to #c<count>. Say "drop" anywhere
	and the server drops the connection; on the next one it joins them again
	and answers each CHATHISTORY with 100 lines."""
	capabilities = "batch server-time message-tags draft/chathistory"
	connections = 0

	def stamp(seconds_ago=0):
		moment = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(seconds=seconds_ago)
		return moment.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (moment.microsecond // 1000)

	async def handle(reader, writer):
		nonlocal connections
		connections += 1
		number = connections
		client = Client(reader, writer)
		client.isupport_extra = "MSGREFTYPES=timestamp CHATHISTORY=100"

		if not await client.register_with_capabilities(capabilities):
			writer.close()
			return

		nick = client.nickname
		names = " ".join(f"member{index}" for index in range(30))

		for channel in range(1, count + 1):
			await client.send(f":{nick}!user@client.textual.test JOIN #c{channel}")
			await client.send(f":{SERVER} 353 {nick} = #c{channel} :{nick} {names}")
			await client.send(f":{SERVER} 366 {nick} #c{channel} :End of /NAMES list.")
			if number == 1:
				await client.send(f"@time={stamp()} :member1!m@peer.test PRIVMSG #c{channel} :first line in this channel")

		answered = 0

		while True:
			line = await client.read_line()
			if line is None:
				break
			command, _, rest = line.partition(" ")
			command = command.upper()
			if command == "PING":
				await client.send(f":{SERVER} PONG {SERVER} {rest}")
			elif command == "PRIVMSG" and rest.endswith(" :drop"):
				log("<<", "dropping the connection")
				writer.close()
				return
			elif command == "CHATHISTORY" and rest.startswith("LATEST "):
				target = rest.split(" ")[1]
				token = f"h{answered}"
				answered += 1
				await client.send(f":{SERVER} BATCH +{token} chathistory {target}")
				for index in range(100):
					await client.send(f"@batch={token};time={stamp(120 - index)} :member{index % 30}!m@peer.test PRIVMSG {target} :replayed message number {index} with some ordinary length of text")
				await client.send(f":{SERVER} BATCH -{token}")
				if answered == count:
					log("<<", f"answered {answered} history requests")

	server = await asyncio.start_server(handle, "127.0.0.1", port)
	print(f"Scenario 'many-channels' with {count} waiting on irc://127.0.0.1:{port}", flush=True)
	await asyncio.sleep(1800)
	server.close()


async def run_backlog_scenario(port, channels=100, lines=400):
	"""Like a bouncer: nothing is asked for, each channel's backlog follows its
	join at once, without a batch. Lines aren't logged: only the time matters."""
	capabilities = "server-time message-tags"

	def stamp(seconds_ago):
		moment = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(seconds=seconds_ago)
		return moment.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (moment.microsecond // 1000)

	async def handle(reader, writer):
		client = Client(reader, writer)

		if not await client.register_with_capabilities(capabilities):
			writer.close()
			return

		nick = client.nickname
		names = " ".join(f"member{index}" for index in range(30))

		for channel in range(1, channels + 1):
			target = f"#c{channel}"
			burst = [f":{nick}!user@client.textual.test JOIN {target}",
					 f":{SERVER} 353 {nick} = {target} :{nick} {names}",
					 f":{SERVER} 366 {nick} {target} :End of /NAMES list."]
			for index in range(lines):
				burst.append(f"@time={stamp(lines * 10 - index * 10)} :member{index % 30}!m@peer.test PRIVMSG {target} :backlog line {index} of {target}, about as long as a chat line")
			await client.send_raw(("\r\n".join(burst) + "\r\n").encode())

		log("<<", f"sent {channels * lines} backlog lines")

		while True:
			line = await client.read_line()
			if line is None:
				break
			command, _, rest = line.partition(" ")
			if command.upper() == "PING":
				await client.send(f":{SERVER} PONG {SERVER} {rest}")

	server = await asyncio.start_server(handle, "127.0.0.1", port)
	print(f"Scenario 'backlog' waiting on irc://127.0.0.1:{port}", flush=True)
	await asyncio.sleep(1800)
	server.close()


async def run_review_missed_scenario(port):
	capabilities = "batch server-time message-tags draft/chathistory draft/read-marker"
	connections = 0

	def stamp(seconds_ago=0):
		moment = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(seconds=seconds_ago)
		return moment.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (moment.microsecond // 1000)

	async def handle(reader, writer):
		nonlocal connections
		connections += 1
		number = connections
		client = Client(reader, writer)
		client.isupport_extra = "MSGREFTYPES=timestamp CHATHISTORY=100"

		if not await client.register_with_capabilities(capabilities):
			writer.close()
			return

		nick = client.nickname

		async def joined():
			await client.send(f":{nick}!user@client.textual.test JOIN #mac")
			await client.send(f":{SERVER} 353 {nick} = #mac :{nick} alice bob")
			await client.send(f":{SERVER} 366 {nick} #mac :End of /NAMES list.")

		async def batch(token, target, lines):
			await client.send(f":{SERVER} BATCH +{token} chathistory {target}")
			for line in lines:
				await client.send(f"@batch={token};{line}")
			await client.send(f":{SERVER} BATCH -{token}")

		if number == 1:
			await joined()
			await client.collect(1)
			await client.send(f"@time={stamp()} :bob!b@bob.test PRIVMSG #mac :say drop when ready")
			await client.send(f"@time={stamp()} :alice!a@alice.test PRIVMSG {nick} :seen before the drop")
			while True:
				line = await client.read_line()
				if line is None:
					return
				command, _, rest = line.partition(" ")
				if command.upper() == "PING":
					await client.send(f":{SERVER} PONG {SERVER} {rest}")
				elif command.upper() == "PRIVMSG" and rest.endswith(" :drop"):
					break
			log("<<", "dropping the connection")
			writer.close()
			return

		end = time.monotonic() + 300

		while time.monotonic() < end:
			try:
				line = await asyncio.wait_for(client.read_line(), 1)
			except asyncio.TimeoutError:
				continue
			if line is None:
				break
			command, _, rest = line.partition(" ")
			command = command.upper()
			if command == "PING":
				await client.send(f":{SERVER} PONG {SERVER} {rest}")
			elif command == "JOIN":
				await joined()
			elif command == "MARKREAD":
				target = rest.split(" ")[0]
				await client.send(f":{SERVER} MARKREAD {target} timestamp=*")
			elif command == "CHATHISTORY":
				log("··", line)
				parts = rest.split(" ")
				if parts[0] == "TARGETS":
					await client.send(f":{SERVER} BATCH +t1 draft/chathistory-targets")
					for target in ["#mac", "alice"]:
						await client.send(f"@batch=t1 :{SERVER} CHATHISTORY TARGETS {target} timestamp={stamp()}")
					await client.send(f":{SERVER} BATCH -t1")
				elif parts[1] == "#mac":
					await batch("h1", "#mac", [
						f"time={stamp(9)} :alice!a@alice.test PRIVMSG #mac :{nick}: are you there?",
						f"time={stamp(8)} :bob!b@bob.test PRIVMSG #mac :plain line one",
						f"time={stamp(7)} :{nick}!user@client.textual.test PRIVMSG #mac :{nick}: my own line from my phone",
						f"time={stamp(6)} :bob!b@bob.test PRIVMSG #mac :{nick}, the build is green",
						f"time={stamp(5)} :bob!b@bob.test PRIVMSG #mac :plain line two",
						f"time={stamp(4)} :alice!a@alice.test PRIVMSG #mac :{nick}: ping again",
					])
				elif parts[1].lower() == "alice":
					await batch("h2", "alice", [f"time={stamp(3)} :alice!a@alice.test PRIVMSG {nick} :hi, did you see my question?"])

		writer.close()

	server = await asyncio.start_server(handle, "127.0.0.1", port)
	print(f"Scenario 'review-missed' waiting on irc://127.0.0.1:{port}", flush=True)
	await asyncio.sleep(900)
	server.close()


async def run_chathistory_time_scenario(port):
	capabilities = "batch server-time message-tags draft/chathistory draft/event-playback draft/read-marker"
	connections = 0
	stamps = {}

	def stamp(seconds_ago=0):
		moment = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(seconds=seconds_ago)
		return moment.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (moment.microsecond // 1000)

	async def handle(reader, writer):
		nonlocal connections
		connections += 1
		number = connections
		client = Client(reader, writer)
		client.isupport_extra = "MSGREFTYPES=timestamp CHATHISTORY=100"

		if not await client.register_with_capabilities(capabilities):
			writer.close()
			return

		nick = client.nickname

		async def joined():
			await client.send(f":{nick}!user@client.textual.test JOIN #ch")
			await client.send(f":{SERVER} 353 {nick} = #ch :{nick} gina")
			await client.send(f":{SERVER} 366 {nick} #ch :End of /NAMES list.")

		async def batch(token, target, lines):
			await client.send(f":{SERVER} BATCH +{token} chathistory {target}")
			for line in lines:
				await client.send(f"@batch={token};{line}")
			await client.send(f":{SERVER} BATCH -{token}")

		if number == 1:
			await joined()
			await client.collect(1)
			stamps["line1"] = stamp()
			await client.send(f"@time={stamps['line1']} :gina!g@friend.test PRIVMSG #ch :1 seen live before the drop")
			await client.send(f"@time={stamp()} :gina!g@friend.test PRIVMSG {nick} :private before the drop")
			await client.collect(2)
			log("<<", "dropping the connection")
			writer.close()
			return

		requests = []
		end = time.monotonic() + 15

		while time.monotonic() < end:
			try:
				line = await asyncio.wait_for(client.read_line(), 1)
			except asyncio.TimeoutError:
				continue
			if line is None:
				break
			command, _, rest = line.partition(" ")
			command = command.upper()
			if command == "PING":
				await client.send(f":{SERVER} PONG {SERVER} {rest}")
			elif command == "JOIN":
				await joined()
			elif command == "MARKREAD":
				requests.append(line)
				await client.send(f":{SERVER} MARKREAD {rest} timestamp={stamp()}")
			elif command == "CHATHISTORY":
				requests.append(line)
				parts = rest.split(" ")
				if parts[0] == "TARGETS":
					await client.send(f":{SERVER} BATCH +t1 draft/chathistory-targets")
					for target in ["#ch", "dana", "*status", "NickServ"]:
						await client.send(f"@batch=t1 :{SERVER} CHATHISTORY TARGETS {target} timestamp={stamp()}")
					await client.send(f":{SERVER} BATCH -t1")
				elif parts[1] == "#ch":
					lines = [f"time={stamps['line1']} :gina!g@friend.test PRIVMSG #ch :1 seen live before the drop"]
					lines.append(f"time={stamp(5)} :dana!d@friend.test INVITE {nick} #elsewhere")
					lines += [f"time={stamp(4)} :gina!g@friend.test PRIVMSG #ch :missed {number_}" for number_ in range(2, 100)]
					await batch("h1", "#ch", lines)
				elif parts[1] == "gina":
					await batch("h2", "gina", [f"time={stamp(3)} :gina!g@friend.test PRIVMSG {nick} :private while away"])
				elif parts[1] == "dana":
					await batch("h3", "dana", [f"time={stamp(3)} :dana!d@friend.test PRIVMSG {nick} :a new conversation"])
				elif parts[1] == "NickServ":
					await batch("h4", "NickServ", [f"time={stamp(3)} :NickServ!s@services.test NOTICE {nick} :you are identified"])

		def asked(prefix):
			return next((index for index, line in enumerate(requests) if line.startswith(prefix)), None)

		channel = asked("CHATHISTORY LATEST #ch")
		query = asked("CHATHISTORY LATEST gina")
		marker = asked("MARKREAD gina")

		result(channel is not None and "timestamp=" in requests[channel], f"#ch asked by time: {requests!r}")
		result(not any("msgid=" in line for line in requests), "no request by message ID")
		result(asked("CHATHISTORY TARGETS timestamp=") is not None, "TARGETS asked by time")
		result(asked("CHATHISTORY LATEST dana") is not None, "history for dana, found by TARGETS")
		result(asked("CHATHISTORY LATEST *status") is None, "*status isn't asked for")
		result(query is not None and marker is not None and marker > query, "MARKREAD gina comes after her history")
		await client.collect(240)
		writer.close()

	server = await asyncio.start_server(handle, "127.0.0.1", port)
	print(f"Scenario 'chathistory-time' waiting on irc://127.0.0.1:{port}", flush=True)
	await asyncio.sleep(300)
	server.close()


async def run_chathistory_scenario(port):
	capabilities = "batch server-time message-tags draft/chathistory"
	connections = 0

	def stamp(seconds_ago):
		moment = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(seconds=seconds_ago)
		return moment.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (moment.microsecond // 1000)

	async def handle(reader, writer):
		nonlocal connections
		connections += 1
		number = connections
		client = Client(reader, writer)

		if not await client.register_with_capabilities(capabilities):
			writer.close()
			return

		nick = client.nickname

		if number == 1:
			await client.send(f":{nick}!user@client.textual.test JOIN #ch")
			await client.send(f":{SERVER} 353 {nick} = #ch :{nick} gina")
			await client.send(f":{SERVER} 366 {nick} #ch :End of /NAMES list.")
			await client.collect(1)
			stamps["line1"] = stamp(0)
			await client.send(f"@msgid=m1;time={stamps['line1']} :gina!g@friend.test PRIVMSG #ch :1 seen live before the drop")
			await client.collect(2)
			log("<<", "dropping the connection")
			writer.close()
			return

		requested = None
		end = time.monotonic() + 30

		while time.monotonic() < end:
			try:
				line = await asyncio.wait_for(client.read_line(), 1)
			except asyncio.TimeoutError:
				continue
			if line is None:
				break
			command, _, rest = line.partition(" ")
			command = command.upper()
			if command == "PING":
				await client.send(f":{SERVER} PONG {SERVER} {rest}")
			elif command == "JOIN":
				await client.send(f":{nick}!user@client.textual.test JOIN #ch")
				await client.send(f":{SERVER} 353 {nick} = #ch :{nick} gina")
				await client.send(f":{SERVER} 366 {nick} #ch :End of /NAMES list.")
			elif command == "CHATHISTORY" and not rest.upper().startswith("TARGETS"):
				requested = line
				await client.send(f":{SERVER} BATCH +h1 chathistory #ch")
				await client.send(f"@batch=h1;msgid=m1;time={stamps['line1']} :gina!g@friend.test PRIVMSG #ch :1 seen live before the drop")
				await client.send(f"@batch=h1;msgid=m2;time={stamp(0)} :gina!g@friend.test PRIVMSG #ch :2 missed while disconnected")
				await client.send(f"@batch=h1;msgid=m3;time={stamp(0)} :{nick}!user@client.textual.test PRIVMSG #ch :3 my own line from another client")
				await client.send(f":{SERVER} BATCH -h1")
				break

		result(requested == "CHATHISTORY LATEST #ch msgid=m1 100", f"request after the rejoin: {requested!r}")
		await client.collect(240)
		writer.close()

	stamps = {}
	server = await asyncio.start_server(handle, "127.0.0.1", port)
	print(f"Scenario 'chathistory' waiting on irc://127.0.0.1:{port}", flush=True)
	await asyncio.sleep(300)
	server.close()


async def run_event_playback_scenario(port):
	capabilities = "batch server-time message-tags draft/chathistory draft/event-playback draft/pre-away"
	connections = 0
	moments = {}

	def stamp_at(moment):
		return moment.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (moment.microsecond // 1000)

	def now():
		return datetime.datetime.now(datetime.timezone.utc)

	async def join(client, nick):
		await client.send(f":{nick}!user@client.textual.test JOIN #ch")
		await client.send(f":{SERVER} 353 {nick} = #ch :{nick} @gina bob dave erin")
		await client.send(f":{SERVER} 366 {nick} #ch :End of /NAMES list.")

	async def handle(reader, writer):
		nonlocal connections
		connections += 1
		number = connections
		client = Client(reader, writer)

		if not await client.register_with_capabilities(capabilities):
			writer.close()
			return

		nick = client.nickname

		if number == 1:
			await join(client, nick)
			await client.collect(1)
			moments["line1"] = now()
			await client.send(f"@msgid=m1;time={stamp_at(moments['line1'])} :gina!g@friend.test PRIVMSG #ch :1 seen live before the drop")
			seen = 0
			while await client.collect(1):
				said = [line for line in client.received[seen:] if line.upper().startswith("PRIVMSG ") and line.endswith(" :drop")]
				seen = len(client.received)
				if said:
					break
			moments["early"] = now() - datetime.timedelta(seconds=1)
			moments["drop"] = now()
			log("<<", "dropping the connection")
			writer.close()
			return

		result(any(line.upper().startswith("AWAY") for line in client.registration_lines), "AWAY sent before registration ended (pre-away)")

		end = time.monotonic() + 60
		while time.monotonic() < end:
			try:
				line = await asyncio.wait_for(client.read_line(), 1)
			except asyncio.TimeoutError:
				continue
			if line is None:
				break
			command, _, rest = line.partition(" ")
			command = command.upper()
			if command == "PING":
				await client.send(f":{SERVER} PONG {SERVER} {rest}")
			elif command == "JOIN":
				await join(client, nick)
			elif command == "CHATHISTORY" and not rest.upper().startswith("TARGETS"):
				gap = moments["drop"] + datetime.timedelta(milliseconds=300)
				def at(offset):
					return stamp_at(gap + datetime.timedelta(milliseconds=offset))
				await client.send(f":{SERVER} BATCH +h1 chathistory #ch")
				await client.send(f"@batch=h1;msgid=m1;time={stamp_at(moments['line1'])} :gina!g@friend.test PRIVMSG #ch :1 seen live before the drop")
				await client.send(f"@batch=h1;msgid=e0;time={stamp_at(moments['early'])} :early!e@early.test JOIN #ch")
				await client.send(f"@batch=h1;msgid=e1;time={at(0)} :carol!c@carol.test JOIN #ch")
				await client.send(f"@batch=h1;msgid=e2;time={at(10)} :bob!b@bob.test PART #ch :bye")
				await client.send(f"@batch=h1;msgid=e3;time={at(20)} :dave!d@dave.test QUIT :gone home")
				await client.send(f"@batch=h1;msgid=e4;time={at(30)} :erin!e@erin.test NICK :erin2")
				await client.send(f"@batch=h1;msgid=e5;time={at(40)} :gina!g@friend.test TOPIC #ch :Topic set while you were away")
				await client.send(f"@batch=h1;msgid=e6;time={at(50)} :gina!g@friend.test MODE #ch +o carol")
				await client.send(f"@batch=h1;msgid=e7;time={at(60)} :gina!g@friend.test KICK #ch carol :no reason")
				await client.send(f"@batch=h1;msgid=m2;time={at(70)} :gina!g@friend.test PRIVMSG #ch :2 missed while disconnected")
				await client.send(f"@batch=h1;msgid=e8;time={at(80)} :{nick}!user@client.textual.test JOIN #ch")
				await client.send(f"@batch=h1;msgid=e9;time={stamp_at(now() + datetime.timedelta(seconds=5))} :frank!f@frank.test JOIN #ch")
				await client.send(f":{SERVER} BATCH -h1")
				break

		await client.collect(240)
		writer.close()

	server = await asyncio.start_server(handle, "127.0.0.1", port)
	print(f"Scenario 'event-playback' waiting on irc://127.0.0.1:{port}", flush=True)
	await asyncio.sleep(300)
	server.close()


async def run_sts_scenario(port):
	tls_port = port + 1

	tls_context = ssl.create_default_context(ssl.Purpose.CLIENT_AUTH)
	tls_context.load_cert_chain(os.path.join(CERTIFICATE_DIRECTORY, "fullchain.pem"),
								os.path.join(CERTIFICATE_DIRECTORY, "privkey.pem"))

	async def plaintext(reader, writer):
		client = Client(reader, writer)
		log("<<", "plaintext connection: offering sts=port=%d" % tls_port)
		if await client.register_with_capabilities(f"sts=port={tls_port}"):
			await client.collect(10)
			result(False, "the client stayed on plaintext after the sts offer")
		else:
			result(True, "the client left the plaintext connection after the sts offer")
		writer.close()

	async def secure(reader, writer):
		client = Client(reader, writer)
		log("<<", "TLS connection: offering sts=duration=300")
		result(True, "the client connected with TLS on %d" % tls_port)
		if await client.register_with_capabilities("sts=duration=300 server-time"):
			while await client.collect(3600):
				pass
		writer.close()

	servers = [await asyncio.start_server(plaintext, "127.0.0.1", port),
			   await asyncio.start_server(secure, "127.0.0.1", tls_port, ssl=tls_context)]

	print(f"Scenario 'sts' waiting on irc://localhost:{port} (TLS on {tls_port})", flush=True)

	await asyncio.sleep(600)

	for server in servers:
		server.close()


# WebSocket: a hand-written server side of RFC 6455, enough for one client

class WebSocketClient(Client):
	"""A Client whose lines travel as WebSocket messages: one line per message,
	without CR LF. Records the frame type of every message and any line ending."""

	def __init__(self, reader, writer, subprotocol):
		super().__init__(reader, writer)
		self.subprotocol = subprotocol
		self.opcodes = set()
		self.line_endings = 0
		self.closed_by_client = False

	async def send(self, line, raw=None):
		data = raw if raw is not None else line.encode()
		opcode = 0x2 if self.subprotocol == "binary.ircv3.net" else 0x1
		log(">>", line if raw is None else f"{line} <{data.hex()}>")
		await self.send_frame(opcode, data)

	async def send_frame(self, opcode, data):
		header = bytes([0x80 | opcode])
		if len(data) < 126:
			header += bytes([len(data)])
		elif len(data) < 65536:
			header += bytes([126]) + len(data).to_bytes(2, "big")
		else:
			header += bytes([127]) + len(data).to_bytes(8, "big")
		self.writer.write(header + data)
		await self.writer.drain()

	async def read_frame(self):
		try:
			first, second = await self.reader.readexactly(2)
			length = second & 0x7f
			if length == 126:
				length = int.from_bytes(await self.reader.readexactly(2), "big")
			elif length == 127:
				length = int.from_bytes(await self.reader.readexactly(8), "big")
			mask = await self.reader.readexactly(4) if second & 0x80 else b""
			payload = await self.reader.readexactly(length)
		except (asyncio.IncompleteReadError, ConnectionResetError):
			return None, None
		if mask:
			payload = bytes(byte ^ mask[index % 4] for index, byte in enumerate(payload))
		return first & 0x0f, payload

	async def read_line(self):
		while True:
			opcode, payload = await self.read_frame()
			if opcode is None:
				return None
			if opcode == 0x8:
				self.closed_by_client = True
				log("<<", "close frame")
				return None
			if opcode == 0x9:
				await self.send_frame(0xa, payload)
				continue
			if opcode in (0x1, 0x2):
				break
		self.opcodes.add("binary" if opcode == 0x2 else "text")
		if payload.endswith(b"\n") or payload.endswith(b"\r"):
			self.line_endings += 1
		try:
			line = payload.decode()
		except UnicodeDecodeError:
			line = payload.decode(errors="replace") + f" <not UTF-8: {payload.hex()}>"
		log("<<", line)
		return line


async def websocket_handshake(reader, writer):
	"""Answers the HTTP upgrade. The path decides: /missing is 404, /text agrees
	to text.ircv3.net only, /none to no subprotocol; anything else to the
	client's first choice. Returns the subprotocol ("" for none), or None."""
	import base64
	import hashlib

	request = b""
	while b"\r\n\r\n" not in request:
		chunk = await reader.read(4096)
		if not chunk:
			return None
		request += chunk

	lines = request.decode(errors="replace").split("\r\n")
	path = lines[0].split(" ")[1] if len(lines[0].split(" ")) > 1 else "/"
	headers = {}
	for line in lines[1:]:
		name, _, value = line.partition(":")
		headers[name.strip().lower()] = value.strip()

	offered = [item.strip() for item in headers.get("sec-websocket-protocol", "").split(",") if item.strip()]
	log("<<", f"GET {path}, subprotocols offered: {', '.join(offered) or 'none'}")

	if path == "/missing":
		writer.write(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
		await writer.drain()
		log(">>", "HTTP 404")
		return None

	if path == "/text":
		chosen = "text.ircv3.net" if "text.ircv3.net" in offered else ""
	elif path == "/none":
		chosen = ""
	else:
		chosen = offered[0] if offered else ""

	accept = base64.b64encode(hashlib.sha1((headers.get("sec-websocket-key", "") + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
	response = f"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {accept}\r\n"
	if chosen:
		response += f"Sec-WebSocket-Protocol: {chosen}\r\n"
	writer.write((response + "\r\n").encode())
	await writer.drain()
	log(">>", f"101, subprotocol {chosen or 'none'}")
	return chosen


async def run_websocket_scenario(port):
	"""See scenario_websocket."""
	finished = asyncio.Event()

	async def handle(reader, writer):
		subprotocol = await websocket_handshake(reader, writer)
		if subprotocol is None:
			writer.close()
			return

		client = WebSocketClient(reader, writer, subprotocol)

		if not await client.register_with_capabilities("server-time"):
			writer.close()
			return

		me = client.nickname
		await client.send(f":{me}!user@client.textual.test JOIN #ws")
		await client.send(f":{SERVER} 353 {me} = #ws :{me} alice")
		await client.send(f":{SERVER} 366 {me} #ws :End of /NAMES list.")
		await client.send(f":alice!a@alice.test PRIVMSG #ws :Hello over WebSocket ({subprotocol or 'no subprotocol'})")

		seen = 0
		while await client.collect(1):
			for line in client.received[seen:]:
				command, _, rest = line.partition(" ")
				if command.upper() != "PRIVMSG":
					continue
				if rest.endswith(" :latin"):
					await client.send(":alice!a@alice.test PRIVMSG #ws :caf\u00e9 (Latin-1)", raw=":alice!a@alice.test PRIVMSG #ws :caf\xe9 (Latin-1)".encode("latin-1"))
				elif rest.endswith(" :close"):
					log(">>", "close frame (1000)")
					await client.send_frame(0x8, (1000).to_bytes(2, "big") + b"bye")
			seen = len(client.received)

		expected = {"binary.ircv3.net": {"binary"}, "text.ircv3.net": {"text"}, "": {"text"}}[subprotocol]
		passed = client.opcodes <= expected and client.line_endings == 0
		print(f"RESULT: {'PASS' if passed else 'FAIL'} (subprotocol {subprotocol or 'none'}; client sent {', '.join(sorted(client.opcodes)) or 'nothing'} messages; {client.line_endings} with a line ending)", flush=True)
		writer.close()

	server = await asyncio.start_server(handle, "127.0.0.1", port)
	print(f"Scenario 'websocket' waiting on ws://127.0.0.1:{port} (/text, /none, /missing)", flush=True)
	await finished.wait()


async def main():
	parser = argparse.ArgumentParser(description="Scripted IRC server for testing Textual Dev")
	parser.add_argument("scenario", nargs="?", choices=SCENARIOS.keys())
	parser.add_argument("--port", type=int, default=6680)
	parser.add_argument("--tls", action="store_true", help="use TLS (always on for the TLS scenarios)")
	parser.add_argument("--list", action="store_true", help="list the scenarios")
	arguments = parser.parse_args()

	if arguments.list or arguments.scenario is None:
		for name, function in SCENARIOS.items():
			print(f"{name}: {' '.join(function.__doc__.split())}")
		return

	scenario = SCENARIOS[arguments.scenario]
	finished = asyncio.Event()

	use_tls = arguments.tls or arguments.scenario in TLS_SCENARIOS
	tls_context = None

	if use_tls:
		tls_context = ssl.create_default_context(ssl.Purpose.CLIENT_AUTH)
		tls_context.load_cert_chain(os.path.join(CERTIFICATE_DIRECTORY, "fullchain.pem"),
									os.path.join(CERTIFICATE_DIRECTORY, "privkey.pem"))

	Events.reconnected = asyncio.Event()
	Events.redirect_port = arguments.port + 1
	Events.dcc_port = arguments.port + 10
	connections = 0

	async def handle(reader, writer):
		nonlocal connections
		connections += 1

		if connections > 1:
			Events.reconnected_with_tls = use_tls
			Events.reconnected.set()
			writer.close()
			return

		if arguments.scenario == "silent":
			log("<<", "connection accepted; staying silent for two minutes")
			await asyncio.sleep(120)
			writer.close()
			finished.set()
			return

		client = Client(reader, writer)

		if arguments.scenario in OWN_REGISTRATION_SCENARIOS:
			await scenario(client)
		elif await client.register():
			await scenario(client)

		writer.close()
		finished.set()

	async def handle_redirect(reader, writer):
		# Plain TCP: a TLS client starts with a handshake record (0x16)
		try:
			first = await asyncio.wait_for(reader.read(1), 5)
		except asyncio.TimeoutError:
			first = b""

		log("<<", f"redirected connection starts with {first.hex() or 'nothing'}")

		Events.reconnected_with_tls = (first == b"\x16")
		Events.reconnected.set()
		writer.close()

	if arguments.scenario == "sts":
		await run_sts_scenario(arguments.port)
		return

	if arguments.scenario == "chathistory":
		await run_chathistory_scenario(arguments.port)
		return

	if arguments.scenario in ("many-50", "many-200"):
		await run_many_channels_scenario(arguments.port, int(arguments.scenario.split("-")[1]))
		return

	if arguments.scenario == "backlog":
		await run_backlog_scenario(arguments.port)
		return

	if arguments.scenario == "chathistory-time":
		await run_chathistory_time_scenario(arguments.port)
		return

	if arguments.scenario == "review-missed":
		await run_review_missed_scenario(arguments.port)
		return

	if arguments.scenario == "event-playback":
		await run_event_playback_scenario(arguments.port)
		return

	if arguments.scenario == "websocket":
		await run_websocket_scenario(arguments.port)
		return

	servers = [await asyncio.start_server(handle, "127.0.0.1", arguments.port, ssl=tls_context)]

	if arguments.scenario == "redirect-tls":
		servers.append(await asyncio.start_server(handle_redirect, "127.0.0.1", Events.redirect_port))

	scheme = "ircs" if use_tls else "irc"
	print(f"Scenario '{arguments.scenario}' waiting on {scheme}://127.0.0.1:{arguments.port}", flush=True)

	await finished.wait()

	for server in servers:
		server.close()


if __name__ == "__main__":
	try:
		asyncio.run(main())
	except KeyboardInterrupt:
		sys.exit(0)
