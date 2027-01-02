"""Chromium for the live test: one isolated session per tester, kept open
between calls. Interface: browser.sh --help."""

import asyncio
import contextlib
import json
import pathlib
import re
import socket
import sys
import time
from urllib.parse import urlparse

EXPERT_ONLY = {"open", "size", "scheme", "tree", "eval", "axe"}

# A native dropdown or date picker never shows up in a screenshot.
NATIVE_CONTROL = """([x, y]) => {
  const e = document.elementFromPoint(x, y)?.closest('select, input');
  if (!e || e.disabled) return null;
  if (e.tagName === 'SELECT') return [...e.options].map(o => o.label);
  return ['date', 'time', 'datetime-local', 'month', 'week', 'color'].includes(e.type) ? e.type : null;
}"""

AXE = """async () => (await axe.run()).violations.map(v =>
  `${v.impact} ${v.id}: ${v.help} (${v.nodes.length}x)\\n` +
  v.nodes.slice(0, 5).map(n => '    ' + n.target.join(' ')).join('\\n')).join('\\n') || 'no violations found'"""


class Session:
    def __init__(self, folder, limit):
        self.folder, self.limit = folder, limit
        self.steps = 0
        self.notes = []
        self.page = self.context = self.dialog = self.chooser = self.control = self.blocked = None
        self.dialog_open = asyncio.Event()
        self.loading = set()

    def record(self, file, **row):
        with open(self.folder / file, "a") as f:
            f.write(json.dumps({"t": round(time.time(), 1), **row}) + "\n")

    def attach(self, page):
        if self.page:
            self.notes.append("a new tab opened and is now shown (close-tab returns)")
        self.page = page
        page.on("dialog", self.on_dialog)
        page.on("filechooser", self.on_chooser)
        page.on("download", lambda d: self.notes.append(f"file downloaded: {d.suggested_filename}"))
        page.on("pageerror", lambda e: self.record("events.jsonl", kind="page error", text=str(e)[:500]))
        page.on(
            "console",
            lambda m: m.type == "error" and self.record("events.jsonl", kind="console error", text=m.text[:500]),
        )
        page.on("requestfinished", self.on_finished)

    def on_dialog(self, dialog):
        self.dialog = dialog
        self.dialog_open.set()

    def on_chooser(self, chooser):
        self.chooser = chooser
        self.notes.append("a file dialog is open: upload <path>")

    def on_request(self, request):
        if request.resource_type in ("document", "fetch", "xhr"):
            self.loading.add(request)

    async def settle(self):
        """Without this, a screenshot shows the old page while the next one loads."""
        end = time.monotonic() + 3
        while self.loading and not self.dialog and time.monotonic() < end:
            await asyncio.sleep(0.05)
        await asyncio.sleep(0.1)

    def on_finished(self, request):
        self.loading.discard(request)
        ms = round(request.timing["responseEnd"])
        if ms > 1000:
            self.record("events.jsonl", kind="slow request", ms=ms, url=request.url)


class Server:
    def __init__(self, folder, hosts, browser):
        self.folder, self.hosts, self.browser = folder, hosts, browser
        self.sessions = {}
        self.stopped = asyncio.Event()

    async def start(self, name, url, size="1280x800", limit="0"):
        if name in self.sessions or not name.replace("-", "").isalnum():
            raise ValueError("session name is taken or not made of letters, digits and -")
        folder = self.folder / name
        folder.mkdir()
        s = Session(folder, int(limit))
        width, height = map(int, size.split("x"))
        s.context = await self.browser.new_context(
            viewport={"width": width, "height": height}, has_touch=width < 600, is_mobile=width < 600
        )
        s.context.set_default_timeout(20000)
        s.context.on("page", s.attach)
        s.context.on("request", s.on_request)
        s.context.on("requestfailed", lambda r: s.loading.discard(r))

        async def guard(route):
            # shortcut: redirects are not intercepted, check the final URL if an app redirects off-site
            request = route.request
            host = urlparse(request.url).hostname
            if request.is_navigation_request() and host and host not in self.hosts:
                s.notes.append(f"the link leads to {host}, outside this test; it was not opened")
                s.record("events.jsonl", kind="external link", url=request.url)
                await route.abort()
            else:
                await route.continue_()

        await s.context.route("**/*", guard)
        s.context.on(
            "response",
            lambda r: (
                r.status >= 400
                and s.record("events.jsonl", kind="http error", status=r.status, method=r.request.method, url=r.url)
            ),
        )
        await s.context.new_page()
        self.sessions[name] = s
        return await self.act(s, "open", [url])

    async def act(self, s, cmd, args):
        """Run one action and show the result, also when a dialog blocks the page."""
        if s.dialog and cmd != "dialog":
            return f"A dialog blocks the page: {s.dialog.message!r}. Answer with: dialog accept [text] | dialog dismiss"
        if s.limit and s.steps >= s.limit:
            return "Your patience is used up. Stop here and write your report."
        s.steps += 1
        s.dialog_open.clear()
        action = s.blocked if cmd == "dialog" else asyncio.ensure_future(self.run(s, cmd, args))
        output = None
        if cmd == "dialog":
            if not s.dialog:
                raise ValueError("no dialog is open")
            dialog, s.dialog, s.blocked = s.dialog, None, None
            await (dialog.accept(*args[1:2]) if args[0] == "accept" else dialog.dismiss())
        opened = asyncio.ensure_future(s.dialog_open.wait())
        waiting = {opened} | ({action} if action else set())
        await asyncio.wait(waiting, timeout=45, return_when=asyncio.FIRST_COMPLETED)
        # A dialog can also open shortly after the action has finished.
        await asyncio.sleep(0.4)
        await s.settle()
        shot = None
        if s.dialog:
            s.blocked = action
            d = s.dialog
            s.notes.append(f"a {d.type} dialog opened: {d.message!r}. Answer: dialog accept [text] | dialog dismiss")
        else:
            if action:
                output = await action
            with contextlib.suppress(Exception):
                await s.page.wait_for_load_state("load", timeout=10000)
            shot = str(s.folder / f"{s.steps:03}.png")
            await s.page.screenshot(path=shot)
        opened.cancel()
        notes, s.notes = s.notes, []
        s.record("log.jsonl", n=s.steps, cmd=cmd, args=args, url=s.page.url, shot=shot, notes=notes)
        lines = [f"step {s.steps}" + (f" of {s.limit}" if s.limit else ""), f"address: {s.page.url}"]
        lines += [f"note: {n}" for n in notes]
        lines += [f"screenshot: {shot}"] if shot else []
        return "\n".join(lines + ([str(output)] if output is not None else []))

    async def run(self, s, cmd, args):
        page = s.page
        match cmd, args:
            case "open", [url]:
                await page.goto(url)
            case "click" | "dblclick" | "hover", [x, y]:
                x, y = float(x), float(y)
                control = await page.evaluate(NATIVE_CONTROL, [x, y]) if cmd == "click" else None
                if control:
                    handle = await page.evaluate_handle(
                        "([x, y]) => document.elementFromPoint(x, y).closest('select, input')", [x, y]
                    )
                    s.control = handle.as_element()
                    await s.control.focus()
                    s.notes.append(
                        f"a {control} picker is open: choose <ISO value>"
                        if isinstance(control, str)
                        else f"a list is open: {control}. Pick with: choose <entry>"
                    )
                elif cmd == "hover":
                    await page.mouse.move(x, y)
                else:
                    await getattr(page.mouse, cmd)(x, y)
            case "choose", [value]:
                if not s.control:
                    raise ValueError("no list or picker is open, click it first")
                is_list = await s.control.evaluate("e => e.tagName === 'SELECT'")
                await (s.control.select_option(label=value) if is_list else s.control.fill(value))
            case "type", [text]:
                await page.keyboard.type(text)
            case "key", [key]:
                await page.keyboard.press(re.sub(r"(?i)\bctrl\+", "Control+", key))
            case "scroll", [dy]:
                await page.mouse.wheel(0, float(dy))
            case "back", []:
                await page.go_back()
            case "reload", []:
                await page.reload()
            case "look", []:
                pass
            case "wait", [seconds]:
                await asyncio.sleep(min(float(seconds), 30))
            case "upload", [path]:
                if not s.chooser:
                    raise ValueError("no file dialog is open")
                await s.chooser.set_files(path)
                s.chooser = None
            case "close-tab", []:
                if len(s.context.pages) < 2:
                    raise ValueError("this is the only tab")
                await page.close()
                s.page = s.context.pages[-1]
            case "size", [size]:
                width, height = map(int, size.split("x"))
                await page.set_viewport_size({"width": width, "height": height})
            case "scheme", [scheme]:
                await page.emulate_media(color_scheme=scheme)
            case "tree", []:
                return await page.locator("body").aria_snapshot()
            case "eval", [js]:
                return json.dumps(await page.evaluate(js), indent=1)
            case "axe", []:
                await page.evaluate((self.folder / "axe.min.js").read_text() + "; 0")
                return await page.evaluate(AXE)
            case _:
                raise ValueError("unknown command or wrong number of arguments, see browser.sh --help")

    async def handle(self, reader, writer):
        try:
            name, cmd, *args = json.loads(await reader.readline())
            if cmd in ("type", "choose") and args:
                args = [" ".join(args)]
            if (name, cmd) == ("-", "stop"):
                self.stopped.set()
                reply = "stopped"
            elif (name, cmd) == ("-", "start"):
                reply = await self.start(*args)
            elif name not in self.sessions:
                raise ValueError(f"no session {name!r}")
            elif cmd in EXPERT_ONLY and not name.startswith("expert"):
                raise ValueError(f"{cmd} is not available to testers")
            else:
                reply = await self.act(self.sessions[name], cmd, args)
            ok = True
        except Exception as e:
            ok, reply = False, f"error: {str(e)[:600]}"
        writer.write(json.dumps([ok, reply]).encode())
        await writer.drain()
        writer.close()


async def serve(folder, hosts):
    from playwright.async_api import async_playwright

    async with async_playwright() as p:
        browser = await p.chromium.launch()
        server = Server(folder, hosts, browser)
        async with await asyncio.start_unix_server(server.handle, folder / "sock", limit=2**20):
            print("ready", flush=True)
            await server.stopped.wait()
        await browser.close()
    (folder / "sock").unlink(missing_ok=True)


def send(folder, request):
    with socket.socket(socket.AF_UNIX) as s:
        s.settimeout(100)
        s.connect(str(folder / "sock"))
        s.sendall(json.dumps(request).encode() + b"\n")
        ok, reply = json.loads(b"".join(iter(lambda: s.recv(65536), b"")))
    print(reply)
    return 0 if ok else 1


if __name__ == "__main__":
    mode, folder, *rest = sys.argv[1:]
    if mode == "serve":
        asyncio.run(serve(pathlib.Path(folder), set(rest)))
    else:
        sys.exit(send(pathlib.Path(folder), rest))
