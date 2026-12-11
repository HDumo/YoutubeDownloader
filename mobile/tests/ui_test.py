"""Drives the real mobile web app in Chromium with iPhone / Pixel / desktop emulation.
Run:  python3 -I ui_test.py [screenshot_dir]      (needs: pip install playwright; a Chromium binary)
"""
import glob, os, sys, tempfile, threading, time, importlib.util
from playwright.sync_api import sync_playwright, expect

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("contract_test", os.path.join(HERE, "contract_test.py"))
CT = importlib.util.module_from_spec(spec); spec.loader.exec_module(CT)      # Srv = starts the Python or Go server as a process
IMPLS = [i for i in os.environ.get("YTDL_IMPLS", "python,go").split(",") if i]
SHOTS = sys.argv[1] if len(sys.argv) > 1 else os.path.join(tempfile.gettempdir(), "ytdl-shots")
os.makedirs(SHOTS, exist_ok=True)
PIN = "135790"
CHROME = os.environ.get("CHROME_BIN") or next(iter(glob.glob("/opt/pw-browsers/chromium-*/chrome-linux/chrome")), None)

results = []
def check(name, ok, extra=""):
    results.append((name, bool(ok)))
    print(("PASS  " if ok else "FAIL  ") + name + (("  - " + str(extra)) if (extra and not ok) else ""), flush=True)


def run_device(pw, label, ctx_opts, impl="python"):
    srv = CT.Srv(impl, pin=PIN, extra=(["--mac-features"] if impl == "go" else [])).start()
    base = "http://127.0.0.1:%d" % srv.port
    label = label + "-" + impl
    browser = pw.chromium.launch(executable_path=CHROME, args=["--no-sandbox"])
    ctx = browser.new_context(**ctx_opts)
    page = ctx.new_page()
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    # the app deliberately provokes a few 400/401 answers (wrong PIN, name+many links); those are expected
    page.on("console", lambda m: errors.append(m.text) if m.type == "error" and not any(c in m.text for c in ("status of 400", "status of 401")) else None)
    P = label + ": "
    mobile = ctx_opts.get("viewport", {}).get("width", 1000) < 600
    try:
        # ---- login ----
        page.goto(base)
        expect(page.locator("#login")).to_be_visible()
        check(P + "login screen shown first (locked)", page.locator("#app").is_hidden())
        page.fill("#pin", "000000"); page.click("#loginForm button[type=submit]")
        expect(page.locator("#loginErr")).to_contain_text("Wrong PIN")
        check(P + "wrong PIN rejected", True)
        page.screenshot(path=os.path.join(SHOTS, label + "-1-login.png"))
        page.fill("#pin", PIN); page.click("#loginForm button[type=submit]")
        expect(page.locator("#app")).to_be_visible()
        expect(page.locator("#tabs")).to_be_visible()
        check(P + "right PIN unlocks the app", True)

        # ---- add tab ----
        expect(page.locator("#pill")).to_have_text("Idle")
        check(P + "quality disabled until MP4 ticked", page.locator("#quality").is_disabled())
        page.check("#mp4")
        check(P + "quality enabled after ticking MP4", page.locator("#quality").is_enabled())
        page.select_option("#quality", "720p")
        page.screenshot(path=os.path.join(SHOTS, label + "-2-add.png"))
        page.click("#addBtn")
        expect(page.locator("#toast")).to_contain_text("Paste at least one link")
        page.fill("#urls", "https://youtu.be/wait111\nhttps://youtu.be/second22")
        page.fill("#name", "x"); page.click("#addBtn")
        expect(page.locator("#toast")).to_contain_text("one link at a time")
        check(P + "custom name with several links is refused", True)
        page.fill("#name", ""); page.click("#addBtn")
        expect(page.locator('section[data-tab="queue"]')).to_be_visible()
        check(P + "adding switches to the Queue tab", True)
        expect(page.locator("#queue li")).to_have_count(4)
        kinds = page.locator("#queue li .badge").all_inner_texts()
        check(P + "both links queued as MP3+MP4 in order", kinds == ["MP3", "MP4", "MP3", "MP4"], kinds)
        expect(page.locator("#queueCount")).to_be_visible()
        page.wait_for_selector("#queue li.s-downloading .prog")
        page.screenshot(path=os.path.join(SHOTS, label + "-3-queue-downloading.png"))
        check(P + "progress bar shown while downloading", page.locator("#queue li.s-downloading .prog i").count() == 1)
        expect(page.locator("#pill")).to_contain_text("Downloading")
        page.wait_for_function("document.querySelectorAll('#queue li.s-done').length === 4", timeout=40000)
        check(P + "all four downloads finish", True)
        expect(page.locator("#pill")).to_have_text("Idle")

        # ---- failure, retry, remove ----
        page.click('#tabs button[data-tab="add"]')
        page.uncheck("#mp4"); page.fill("#urls", "https://youtu.be/fail999"); page.click("#addBtn")
        page.wait_for_selector("#queue li.s-failed")
        check(P + "failed download shows the reason", "Video unavailable" in page.locator("#queue li.s-failed .st").inner_text())
        page.screenshot(path=os.path.join(SHOTS, label + "-4-queue-failed.png"))
        page.click('#queue li.s-failed button[data-act="retry"]')
        page.wait_for_selector("#queue li.s-failed")
        page.click('#queue li.s-failed button[data-act="remove"]')
        expect(page.locator("#queue li.s-failed")).to_have_count(0)
        check(P + "retry then remove works", True)
        page.click("#clearBtn"); expect(page.locator("#queue li")).to_have_count(0)
        check(P + "clear finished empties the list", page.locator("#queueEmpty").is_visible())

        # ---- cancel a running one ----
        page.click('#tabs button[data-tab="add"]')
        page.fill("#urls", "https://youtu.be/slow123"); page.click("#addBtn")
        page.wait_for_selector("#queue li.s-downloading")
        page.click('#queue li.s-downloading button[data-act="remove"]')
        expect(page.locator("#queue li")).to_have_count(0, timeout=15000)
        check(P + "running download can be cancelled and disappears", True)

        # ---- files tab ----
        page.click('#tabs button[data-tab="files"]')
        expect(page.locator("#files li.file").first).to_be_visible()
        n = page.locator("#files li.file").count()
        href = page.locator("#files a").first.get_attribute("href")
        resp = page.request.get(base + href)
        check(P + "files tab lists %d files and each can be saved" % n, n >= 4 and resp.status == 200 and len(resp.body()) > 1000)
        check(P + "file link forces a download", "attachment" in resp.headers.get("content-disposition", "") and page.locator("#files a").first.get_attribute("download") is not None)
        page.screenshot(path=os.path.join(SHOTS, label + "-5-files.png"))

        # ---- settings: unit rules, limit, pauses ----
        page.click('#tabs button[data-tab="settings"]')
        card_visible = page.locator("#computerCard").is_visible()
        check(P + ("'This computer' card shown (Go server, opened on the computer itself)" if impl == "go" else "'This computer' card hidden (Python server has no computer controls)"),
              card_visible == (impl == "go"))
        opts = lambda sel: page.locator(sel + " option").all_inner_texts()
        page.select_option("#limU1", "days")
        check(P + "days -> second unit offers Hours/Minutes/Seconds", opts("#limU2") == ["Hours", "Minutes", "Seconds"], opts("#limU2"))
        page.select_option("#limU1", "hours")
        check(P + "hours -> second unit offers Minutes/Seconds", opts("#limU2") == ["Minutes", "Seconds"], opts("#limU2"))
        page.select_option("#limU1", "minutes")
        check(P + "minutes -> second unit offers Seconds", opts("#limU2") == ["Seconds"], opts("#limU2"))
        page.select_option("#limU1", "seconds")
        check(P + "seconds -> second unit disabled", page.locator("#limU2").is_disabled() and page.locator("#limB").is_disabled())
        page.select_option("#pU1", "days")
        check(P + "pause form follows the same rule", opts("#pU2") == ["Hours", "Minutes", "Seconds"], opts("#pU2"))
        page.select_option("#limU1", "hours"); page.select_option("#limU2", "minutes")
        page.fill("#limCount", "3"); page.fill("#limA", "1"); page.fill("#limB", "30")
        page.screenshot(path=os.path.join(SHOTS, label + "-6-settings.png"), full_page=True)
        page.click("#limSave"); expect(page.locator("#toast")).to_contain_text("Limit saved")
        page.reload(); expect(page.locator("#app")).to_be_visible()
        page.click('#tabs button[data-tab="settings"]')
        check(P + "limit survives a page reload", page.input_value("#limCount") == "3" and page.input_value("#limA") == "1"
              and page.input_value("#limU1") == "hours" and page.input_value("#limB") == "30" and page.input_value("#limU2") == "minutes")
        # earlier downloads already used up the 3-per-90-minutes limit -> the next link must wait and say so
        page.click('#tabs button[data-tab="add"]')
        page.fill("#urls", "https://youtu.be/limited1"); page.click("#addBtn")
        expect(page.locator("#pill")).to_contain_text("Limit reached - next download at")
        time.sleep(1.5)
        check(P + "over-limit link waits in the queue and the status says when it will start",
              page.locator("#queue li.s-queued").count() == 1)
        page.click('#tabs button[data-tab="settings"]')
        page.fill("#limCount", "0"); page.click("#limSave")
        page.wait_for_selector("#queue li.s-done", state="attached", timeout=20000)
        expect(page.locator("#pill")).to_have_text("Idle", timeout=20000)
        check(P + "removing the limit (0) lets the waiting link run", True)
        page.click('#tabs button[data-tab="queue"]'); page.click("#clearBtn")
        page.click('#tabs button[data-tab="settings"]')
        page.select_option("#pU1", "hours"); page.fill("#pA", "2"); page.fill("#pB", "0")
        page.click("#pauseFor"); expect(page.locator("#pill")).to_contain_text("Paused until")
        check(P + "'pause for' shows when it ends", True)
        page.click('#tabs button[data-tab="queue"]')
        check(P + "pause button becomes Resume", page.locator("#pauseBtn").inner_text() == "Resume")
        page.click("#pauseBtn"); expect(page.locator("#pill")).to_have_text("Idle")
        page.click('#tabs button[data-tab="settings"]')
        future = time.strftime("%Y-%m-%dT%H:%M", time.localtime(time.time() + 3 * 3600))
        page.fill("#pUntil", future); page.click("#pauseUntil")
        expect(page.locator("#pill")).to_contain_text("Paused until")
        check(P + "'pause until date/time' works", True)
        page.click('#tabs button[data-tab="queue"]'); page.click("#pauseBtn")
        # queued link waits while paused, then runs on resume
        page.click("#pauseBtn"); page.click('#tabs button[data-tab="add"]')
        page.fill("#urls", "https://youtu.be/whilepaused"); page.click("#addBtn")
        page.wait_for_selector("#queue li.s-queued")
        time.sleep(1.5)
        check(P + "link added while paused stays queued", page.locator("#queue li.s-queued").count() == 1)
        page.click("#pauseBtn")
        page.wait_for_selector("#queue li.s-done", timeout=20000)
        check(P + "resume lets it run", True)

        # ---- layout ----
        overflow = page.evaluate("document.documentElement.scrollWidth - window.innerWidth")
        check(P + "no sideways scrolling", overflow <= 0, overflow)
        small = page.evaluate("""() => Array.from(document.querySelectorAll('button, .icon, select, input:not([type=checkbox])'))
            .filter(e => e.offsetParent !== null).map(e => e.getBoundingClientRect()).filter(r => r.height < 40).length""")
        check(P + "every visible control is at least 40px tall (touch friendly)", small == 0, small)
        tabs_ok = page.evaluate("document.getElementById('tabs').getBoundingClientRect().bottom <= window.innerHeight + 1")
        check(P + "tab bar sits inside the screen", tabs_ok)
        check(P + "no JavaScript errors", not errors, errors[:3])
        # sign-in persists across a new page in the same browser (cookie)
        p2 = ctx.new_page(); p2.goto(base); expect(p2.locator("#app")).to_be_visible()
        check(P + "stays signed in on the next visit", True)
    except Exception as exc:
        check(P + "UNEXPECTED: " + type(exc).__name__ + ": " + str(exc)[:300], False)
        try: page.screenshot(path=os.path.join(SHOTS, label + "-error.png"))
        except Exception: pass
    finally:
        browser.close(); srv.close()


def run_tier_ui(pw, impl):
    """Free version limits, buying/activating Premium, and albums - driven in a real (iPhone-sized) browser."""
    import http.server, json as _json
    P = "Tier+Album (%s): " % impl
    class Store(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a, **k): pass
        def do_GET(self):
            body = _json.dumps({"name": "YouTube Downloader Premium", "price": "$0.99", "url": "https://example.com/buy-premium",
                                "message": "Premium lets you queue as many links as you like."}).encode()
            self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(body)))
            self.end_headers(); self.wfile.write(body)
    store = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Store)
    threading.Thread(target=store.serve_forever, daemon=True).start()
    srv = CT.Srv(impl, premium=False, pin=PIN, env={"YTDL_STORE_URL": "http://127.0.0.1:%d/store.json" % store.server_address[1]}).start()
    srv.login()                                              # (for reading the server state in the checks)
    base = "http://127.0.0.1:%d" % srv.port
    browser = pw.chromium.launch(executable_path=CHROME, args=["--no-sandbox"])
    ctx = browser.new_context(**dict(pw.devices["iPhone 13"])); page = ctx.new_page()
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.on("console", lambda m: errors.append(m.text) if m.type == "error" and not any(c in m.text for c in ("status of 40", "status of 402")) else None)
    page.on("dialog", lambda d: d.accept())
    shot = lambda n: page.screenshot(path=os.path.join(SHOTS, "Tier-%s-%s.png" % (impl, n)), full_page=True)
    try:
        page.goto(base); page.fill("#pin", PIN); page.click("#loginForm button[type=submit]")
        expect(page.locator("#app")).to_be_visible()
        # ---- Free version basics
        expect(page.locator("#freeBar")).to_be_visible()
        expect(page.locator("#freeText")).to_contain_text("Free version: one file at a time, 3 per hour. Used 0 of 3")
        check(P + "Add tab explains the Free limits (one file at a time, 3 per hour, 0 of 3 used)", True)
        shot("1-add-free")
        page.click('#tabs button[data-tab="settings"]')
        expect(page.locator("#premStatus")).to_contain_text("Free version")
        expect(page.locator("#buyBtn")).to_be_visible(timeout=15000)
        check(P + "Settings shows the price and a Buy button with the store link",
              "$0.99" in page.locator("#buyBtn").inner_text() and page.locator("#buyBtn").get_attribute("href") == "https://example.com/buy-premium")
        check(P + "hourly-limit controls are locked in Free", page.locator("#limSave").is_disabled() and page.locator("#limitLock").is_visible())
        shot("2-premium-card")
        # ---- no queue: 2 files at once is refused
        page.click('#tabs button[data-tab="add"]')
        page.check("#mp4"); page.fill("#urls", "https://youtu.be/both1"); page.click("#addBtn")
        expect(page.locator("#upgradeBox")).to_be_visible()
        expect(page.locator("#upgradeText")).to_contain_text("one file at a time")
        check(P + "MP3+MP4 together (2 files) is refused with an upgrade offer", page.locator("#queue li").count() == 0)
        shot("3-upgrade-offer")
        page.uncheck("#mp4")
        page.fill("#urls", "https://youtu.be/wait-nq"); page.click("#addBtn")
        page.wait_for_selector("#queue li.s-downloading")
        check(P + "one link at a time is accepted", True)
        page.click('#tabs button[data-tab="add"]')
        page.fill("#urls", "https://youtu.be/second-nq"); page.click("#addBtn")
        expect(page.locator("#upgradeText")).to_contain_text("no queue")
        check(P + "a second link while one is downloading: 'no queue' + upgrade offer", len(srv.state()["jobs"]) == 1)
        page.wait_for_function("document.querySelectorAll('#queue li.s-done').length >= 1", timeout=20000)
        # ---- three files per hour, then the Free limit
        page.click('#tabs button[data-tab="add"]')
        for n in range(2):
            page.fill("#urls", "https://youtu.be/hour%d" % n); page.click("#addBtn")
            page.wait_for_function("document.querySelectorAll('#queue li.s-done').length >= %d" % (n + 2), timeout=30000)
            page.click('#tabs button[data-tab="add"]')
        used = srv.state()["quota"]["used"]
        check(P + "three files used the Free allowance", used == 3, used)
        page.fill("#urls", "https://youtu.be/fourth"); page.click("#addBtn")
        expect(page.locator("#upgradeText")).to_contain_text("3 files per hour")
        expect(page.locator("#upgradeText")).to_contain_text("Next free download")
        expect(page.locator("#freeText")).to_contain_text("Used 3 of 3")
        check(P + "4th file in the hour: refused, shows when the next one is free", len(srv.state()["jobs"]) == 3)
        shot("4-limit-reached")
        # ---- activate Premium
        page.click("#upgradeEnter")
        expect(page.locator("#codeInput")).to_be_visible()
        page.fill("#codeInput", "YTDP-NOT-A-REAL-CODE"); page.click("#activateBtn")
        expect(page.locator("#toast")).to_contain_text("not valid")
        check(P + "a wrong code is rejected", not srv.state()["license"]["premium"])
        page.fill("#codeInput", CT.OTHER_CODE); page.click("#activateBtn")
        expect(page.locator("#toast")).to_contain_text("not valid")
        check(P + "a code signed by someone else is rejected", not srv.state()["license"]["premium"])
        page.fill("#codeInput", "  " + CT.TEST_CODE.lower() + " "); page.click("#activateBtn")
        expect(page.locator("#toast")).to_contain_text("Premium unlocked")
        expect(page.locator("#premStatus")).to_contain_text("Premium is active")
        check(P + "the right code unlocks Premium (pasted in lower case with spaces)", srv.state()["license"]["premium"])
        check(P + "limit controls unlock", page.locator("#limSave").is_enabled() and page.locator("#limitLock").is_hidden())
        shot("5-premium-active")
        # ---- Premium queue + 3 per hour by default
        page.click('#tabs button[data-tab="add"]')
        expect(page.locator("#freeBar")).to_be_hidden()
        page.fill("#urls", "https://youtu.be/pq1\nhttps://youtu.be/pq2\nhttps://youtu.be/pq3"); page.click("#addBtn")
        expect(page.locator("#queue li")).to_have_count(6)
        check(P + "Premium queues many links at once", True)
        expect(page.locator("#pill")).to_contain_text("Limit reached", timeout=15000)
        check(P + "Premium waits for the hourly allowance (default 3 per hour)", True)
        shot("6-premium-queue")
        # ---- albums
        page.click('#tabs button[data-tab="add"]')
        check(P + "album dropdown starts with 'No album'", page.locator("#album option").first.inner_text() == "No album")
        page.select_option("#album", "__new__")
        expect(page.locator("#newAlbum")).to_be_visible()
        page.click('#tabs button[data-tab="settings"]')
        page.fill("#limCount", "0"); page.click("#limSave")
        expect(page.locator("#toast")).to_contain_text("Limit saved")
        page.click('#tabs button[data-tab="queue"]'); page.click("#clearBtn")
        page.wait_for_function("document.querySelectorAll('#queue li.s-queued').length === 0", timeout=40000)
        page.click("#clearBtn")
        page.click('#tabs button[data-tab="add"]')
        page.select_option("#album", "__new__"); page.fill("#newAlbum", "Road Trip")
        page.fill("#urls", "https://youtu.be/albumtrack1"); page.click("#addBtn")
        page.wait_for_selector("#queue li.s-done", timeout=20000)
        page.click('#tabs button[data-tab="add"]')
        check(P + "the new album appears in the dropdown and stays selected", page.locator("#album").input_value() == "Road Trip"
              and "Road Trip" in page.locator("#album option").all_inner_texts())
        shot("7-album-dropdown")
        page.fill("#urls", "https://youtu.be/albumtrack2"); page.click("#addBtn")
        page.wait_for_function("document.querySelectorAll('#queue li.s-done').length >= 2", timeout=20000)
        check(P + "the file lands in the album's folder", os.path.isdir(os.path.join(srv.out, "Road Trip"))
              and len(os.listdir(os.path.join(srv.out, "Road Trip"))) == 2)
        page.click('#tabs button[data-tab="files"]')
        expect(page.locator("#files li.group-title").first).to_contain_text("Road Trip")
        check(P + "Files tab groups downloads by album", "Road Trip" in page.locator("#files li.group-title").all_inner_texts()[0]
              and page.locator("#files li.group-title").first.inner_text().strip().endswith("2"))
        shot("8-files-by-album")
        page.reload(); expect(page.locator("#app")).to_be_visible()
        page.click('#tabs button[data-tab="add"]')
        expect(page.locator("#album")).to_have_value("Road Trip")
        check(P + "the last album is remembered after a reload", True)
        check(P + "no JavaScript errors", not errors, errors[:3])
    except Exception as exc:
        check(P + "UNEXPECTED: " + type(exc).__name__ + ": " + str(exc)[:400], False)
        try: shot("error")
        except Exception: pass
    finally:
        browser.close(); srv.close(); store.shutdown()


def run_go_computer_ui(pw):
    """The Mac-style 'This computer' controls and the first-run setup banner, driven in a real browser (Go server)."""
    import shutil, gzip, http.server, functools, plistlib
    P = "Mac-style: "
    # a tool host that is deliberately slow so the progress banner can be seen
    tools = tempfile.mkdtemp(prefix="ytdl-slow-")
    shutil.copy(CT.FAKE, os.path.join(tools, "yt-dlp_fake")); os.chmod(os.path.join(tools, "yt-dlp_fake"), 0o755)
    with gzip.open(os.path.join(tools, "ffmpeg-fake.gz"), "wb") as g:
        g.write(b"#!/bin/sh\necho 'ffmpeg version fake'\n" + os.urandom(600000))
    class Slow(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *a, **k): pass
        def copyfile(self, src, dst):
            while True:
                chunk = src.read(40000)
                if not chunk: break
                dst.write(chunk); dst.flush(); time.sleep(0.25)
    httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Slow, directory=tools))
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    u = lambda n: "http://127.0.0.1:%d/%s" % (httpd.server_address[1], n)
    srv = CT.Srv("go", fake=False, pin=PIN, extra=["--mac-features"], env={"YTDL_YTDLP_URL": u("yt-dlp_fake"), "YTDL_FFMPEG_URL": u("ffmpeg-fake.gz"), "YTDL_NO_SYSTEM_TOOLS": "1"})
    srv.cmd_orig = srv.cmd; srv.cmd = lambda: [a for a in srv.cmd_orig() if a != "--no-setup"]
    srv.start()
    base = "http://127.0.0.1:%d" % srv.port
    browser = pw.chromium.launch(executable_path=CHROME, args=["--no-sandbox"])
    ctx = browser.new_context(viewport={"width": 1100, "height": 900}); page = ctx.new_page()
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.on("dialog", lambda d: d.accept())
    try:
        page.goto(base); page.fill("#pin", PIN); page.click("#loginForm button[type=submit]")
        expect(page.locator("#app")).to_be_visible()
        expect(page.locator("#setupBar")).to_be_visible(timeout=8000)
        expect(page.locator("#setupText")).to_contain_text("Getting ready")
        check(P + "first-run banner shows download progress", True)
        page.screenshot(path=os.path.join(SHOTS, "Mac-1-first-run-setup.png"))
        expect(page.locator("#pill")).to_contain_text("Getting ready")
        expect(page.locator("#setupBar")).to_be_hidden(timeout=40000)
        check(P + "banner disappears when the helpers are installed", True)
        # a link now downloads with the helper that was just fetched
        page.fill("#urls", "https://youtu.be/macfirst"); page.click("#addBtn")
        page.wait_for_selector("#queue li.s-done", timeout=20000)
        check(P + "queue works right after first-run setup", True)

        page.click('#tabs button[data-tab="settings"]')
        expect(page.locator("#computerCard")).to_be_visible()
        expect(page.locator("#pinShow")).to_have_text(PIN)
        check(P + "settings show the PIN on the computer itself", True)
        expect(page.locator("#folderChoose")).to_be_hidden()
        check(P + "native folder picker hidden when not on a Mac", True)
        page.screenshot(path=os.path.join(SHOTS, "Mac-2-settings.png"), full_page=True)

        plist = os.path.join(srv.home, "Library", "LaunchAgents", "com.hdumo.youtubedownloader.plist")
        page.check("#autoToggle"); expect(page.locator("#toast")).to_contain_text("start when you log in")
        check(P + "'Start when I log in' writes the LaunchAgent", os.path.isfile(plist))
        page.uncheck("#autoToggle"); expect(page.locator("#toast")).to_contain_text("Will not start")
        check(P + "turning it off removes the LaunchAgent", not os.path.exists(plist))

        def reachable():
            try: return srv.raw("GET", "/api/health", auth=False, ip="127.0.0.2")[0] == 200
            except OSError: return False
        check(P + "Wi-Fi access starts OFF (only this computer can connect)", not reachable())
        page.check("#lanToggle"); expect(page.locator("#toast")).to_contain_text("can now connect")
        expect(page.locator("#lanInfo")).to_be_visible()
        check(P + "Wi-Fi switch opens the server to other devices", reachable())
        page.screenshot(path=os.path.join(SHOTS, "Mac-3-wifi-on.png"), full_page=True)
        page.uncheck("#lanToggle"); expect(page.locator("#toast")).to_contain_text("Wi-Fi access is off")
        time.sleep(0.5)
        check(P + "Wi-Fi switch closes it again", not reachable())

        newdir = os.path.join(srv.home, "Music", "From UI")
        page.fill("#folderInput", newdir); page.click("#folderSave")
        expect(page.locator("#toast")).to_contain_text("Folder saved")
        check(P + "save folder can be changed", os.path.isdir(newdir))
        page.fill("#folderInput", "/etc"); page.click("#folderSave")
        expect(page.locator("#toast")).to_contain_text("inside your home folder")
        check(P + "a folder outside the home folder is refused", True)

        page.click("#quitBtn")
        expect(page.locator(".quit-screen")).to_be_visible()
        srv.proc.wait(10)
        check(P + "Quit button shuts the server down", srv.proc.returncode == 0)
        page.screenshot(path=os.path.join(SHOTS, "Mac-4-quit.png"))
        check(P + "no JavaScript errors", not errors, errors[:3])
    except Exception as exc:
        check(P + "UNEXPECTED: " + type(exc).__name__ + ": " + str(exc)[:300], False)
        try: page.screenshot(path=os.path.join(SHOTS, "Mac-error.png"))
        except Exception: pass
    finally:
        browser.close(); srv.close(); httpd.shutdown(); shutil.rmtree(tools, ignore_errors=True)


with sync_playwright() as pw:
    dev = pw.devices
    for impl in IMPLS:
        run_device(pw, "iPhone13", dict(dev["iPhone 13"]), impl)
        run_device(pw, "Pixel7", dict(dev["Pixel 7"]), impl)
        run_device(pw, "Desktop", dict(viewport={"width": 1280, "height": 800}), impl)
        run_device(pw, "iPhoneDark", dict(dev["iPhone 13"], color_scheme="dark"), impl)
    for impl in IMPLS:
        run_tier_ui(pw, impl)
    if "go" in IMPLS:
        run_go_computer_ui(pw)

bad = [n for n, ok in results if not ok]
print("\n%d checks, %d failed" % (len(results), len(bad)))
sys.exit(1 if bad else 0)
