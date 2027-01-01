/**
 * Stuck watch (1 Jan 2027). People said the web app and the portal "get stuck for a few
 * seconds", mostly on iPhone, and nothing recorded it: a freeze is not a crash. This measures it
 * on their own phone and sends totals when they leave (Backend services/stuckWatch.js; Admin →
 * Stuck screens). Totals per page only: no name, number, login or typed text.
 *
 * THE SAME FILE runs in both apps: Frontend src/lib/stuckWatch.js and, in Aorbo_Flutter_app,
 * web/stuck-watch.js (a plain script there, so: no import / export). Change both.
 * It must never slow the page itself: one small timer, frames are counted only during a scroll.
 */
(function (root) {
    "use strict";

    var TICK_MS = 250;
    var FREEZE_MS = 1000;       // nothing could run for this long
    var SLEEP_MS = 30000;       // longer than this = the phone slept, not a freeze
    var SLOW_TAP_MS = 1000;
    var TAP_GIVE_UP_MS = 10000;
    var SLOW_ANSWER_MS = 3000;
    var SLOW_OPEN_MS = 6000;
    var MIN_FPS = 24;           // iPhone Low Power Mode runs at 30, which is not jerky
    var SCROLL_MIN_MS = 400;
    var SCROLL_MAX_MS = 1500;
    var MAX_PAGES = 20;
    var API_RE = /^https?:\/\/[^/]+\/api\//;
    // Slow by nature (files, SMS, the live line), so not "our server was slow".
    var SLOW_BY_NATURE = /upload|document|kyc|image|photo|logo|pdf|export|download|otp|socket/i;

    function pageOf(loc) {
        var raw = loc.hash && loc.hash.indexOf("#/") === 0 ? loc.hash.slice(1) : loc.pathname;
        var parts = String(raw || "/").split(/[?#]/)[0].split("/").map(function (s) {
            // ids, tokens, phone numbers, names in links: never sent
            if (/\d/.test(s) || /^[A-Z]{4,}$/.test(s) || s.length > 30 || s.indexOf("%") >= 0 || s.indexOf("@") >= 0) return ":id";
            return s.replace(/[^a-z0-9_\-]/gi, "-");
        });
        var page = parts.join("/").slice(0, 80).toLowerCase();
        return page.charAt(0) === "/" ? page : "/";
    }

    function deviceOf(nav) {
        var ua = nav.userAgent || "";
        if (/iPhone|iPod/.test(ua)) return "iphone";
        if (/iPad/.test(ua) || (/Macintosh/.test(ua) && nav.maxTouchPoints > 1)) return "ipad";
        return /Android/.test(ua) ? "android" : "computer";
    }

    function browserOf(nav) {
        var ua = nav.userAgent || "";
        if (/SamsungBrowser/.test(ua)) return "samsung";
        if (/Firefox|FxiOS/.test(ua)) return "firefox";
        if (/Edg|OPR|OPiOS|Instagram|FBAN|FBAV|; wv\)/.test(ua)) return "other";
        if (/Chrome|CriOS/.test(ua)) return "chrome";
        return /Safari/.test(ua) ? "safari" : "other";
    }

    /**
     * @param {{ app: "web"|"vendor"|"admin", url: string | (() => string), loader: string, taps?: boolean,
     *   now?: () => number, send?: (url: string, text: string) => void }} opts
     *   loader = selector of the opening screen; gone = the app is open.
     */
    function start(opts) {
        var doc = root.document;
        var nav = root.navigator;
        var now = opts.now || function () { return root.performance.now(); };
        var pages = {};
        var page = null;
        var visitStuck = false;
        var opened = false;
        var seenAll = doc.visibilityState === "visible"; // in front since the start (else opening time is wrong)
        var last = doc.visibilityState === "visible" ? now() : 0;
        var frontSince = 0;
        var tap = null;
        var scroll = null;
        var observer = null;

        function row(name) {
            if (!pages[name]) {
                if (Object.keys(pages).length >= MAX_PAGES) flush();
                pages[name] = { page: name, views: 0, stuck: 0, freezes: 0, worst: 0, scrolls: 0, jerky: 0, taps: 0, slowTaps: 0, calls: 0, slowCalls: 0, opens: 0, slowOpens: 0, openMs: 0 };
            }
            return pages[name];
        }
        function stuck() {
            if (visitStuck) return;
            visitStuck = true;
            row(page).stuck += 1;
        }
        function visit() {
            var p = pageOf(root.location);
            if (p === page) return;
            page = p;
            visitStuck = false;
            row(p).views += 1;
        }
        function open(ms) {
            opened = true;
            visit();
            if (!seenAll) return;
            var r = row(page);
            r.opens += 1;
            r.openMs += Math.round(ms);
            if (ms > SLOW_OPEN_MS) { r.slowOpens += 1; stuck(); }
        }

        function tick() {
            if (doc.visibilityState !== "visible") { last = 0; return; }
            var t = now();
            if (!opened) {
                last = t;
                if (!doc.querySelector(opts.loader)) open(t);
                return;
            }
            visit();
            var gap = last ? t - last - TICK_MS : 0;
            last = t;
            if (gap > FREEZE_MS && gap < SLEEP_MS) {
                var r = row(page);
                r.freezes += 1;
                r.worst = Math.max(r.worst, Math.round(gap));
                stuck();
            }
            if (tap && t - tap.at > TAP_GIVE_UP_MS) endTap(t);
        }

        // ── a scroll by finger: frames a second while it moves ──
        function onMove() {
            if (!opened || scroll || doc.visibilityState !== "visible") return;
            var s = scroll = { from: now(), frames: 0, over: false };
            root.requestAnimationFrame(function frame() {
                if (scroll !== s) return;
                s.frames += 1;
                var ms = now() - s.from;
                if (!s.over && ms < SCROLL_MAX_MS) { root.requestAnimationFrame(frame); return; }
                scroll = null;
                if (ms < SCROLL_MIN_MS) return;
                visit();
                var r = row(page);
                r.scrolls += 1;
                if ((s.frames * 1000) / ms < MIN_FPS) {
                    r.jerky += 1;
                    // one bad scroll is a hiccup; two, and a third of them, is a stuck visit
                    if (r.jerky >= 2 && r.jerky * 3 >= r.scrolls) stuck();
                }
            });
        }
        function onLift() { if (scroll) scroll.over = true; }

        // ── a menu tap: until the page itself changes ──
        function onClick(e) {
            if (!opened || e.button || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
            var a = e.target && e.target.closest ? e.target.closest("a[href]") : null;
            if (!a || a.target === "_blank" || a.origin !== root.location.origin || a.pathname === root.location.pathname) return;
            var main = doc.querySelector("main");
            if (!main) return;
            dropTap();
            tap = { at: Math.min(now(), e.timeStamp > 0 ? e.timeStamp : Infinity), from: root.location.pathname };
            tap.watch = new root.MutationObserver(function () { endTap(now()); });
            tap.watch.observe(main.parentNode || main, { childList: true, subtree: true });
        }
        function dropTap() {
            if (tap) tap.watch.disconnect();
            tap = null;
        }
        function endTap(t) {
            var done = tap;
            if (!done) return;
            if (root.location.pathname === done.from && t - done.at <= TAP_GIVE_UP_MS) return; // not gone anywhere yet
            dropTap();
            if (root.location.pathname === done.from) return; // the page asked something first, or stayed
            visit();
            var r = row(page);
            r.taps += 1;
            if (t - done.at > SLOW_TAP_MS) { r.slowTaps += 1; stuck(); }
        }

        function onAnswers(list) {
            if (!opened && !doc.querySelector(opts.loader)) open(now()); // just opened, before the next tick
            if (!opened || doc.visibilityState !== "visible") return;
            list.getEntries().forEach(function (e) {
                if (!API_RE.test(e.name) || SLOW_BY_NATURE.test(e.name.split("?")[0]) || e.startTime < frontSince) return;
                visit();
                var r = row(page);
                r.calls += 1;
                if (e.duration > SLOW_ANSWER_MS) { r.slowCalls += 1; stuck(); }
            });
        }

        function flush() {
            var out = Object.keys(pages).map(function (k) { return pages[k]; });
            pages = {};
            if (!out.length) return;
            try {
                send(typeof opts.url === "function" ? opts.url() : opts.url, JSON.stringify({ app: opts.app, device: deviceOf(nav), browser: browserOf(nav), pages: out }));
            } catch (e) { /* measuring must never break the page */ }
        }
        function send(url, text) {
            if (opts.send) { opts.send(url, text); return; }
            // text/plain: the browser sends it even while the page closes, with no extra question first
            if (nav.sendBeacon) nav.sendBeacon(url, new root.Blob([text], { type: "text/plain" }));
        }
        function leave() {
            // gave up while it was still opening: that is the worst case, so count it
            if (!opened && seenAll && now() > SLOW_OPEN_MS) open(now());
            seenAll = seenAll && opened;
            last = 0;
            scroll = null;
            dropTap();
            flush();
        }
        function onVisibility() {
            if (doc.visibilityState !== "visible") { leave(); return; }
            last = now();
            frontSince = last;
        }

        var timer = root.setInterval(tick, TICK_MS);
        doc.addEventListener("visibilitychange", onVisibility);
        root.addEventListener("pagehide", leave);
        doc.addEventListener("touchmove", onMove, { passive: true, capture: true });
        doc.addEventListener("touchend", onLift, { passive: true, capture: true });
        doc.addEventListener("touchcancel", onLift, { passive: true, capture: true });
        if (opts.taps) doc.addEventListener("click", onClick, true);
        try {
            observer = new root.PerformanceObserver(onAnswers);
            observer.observe({ type: "resource" });
        } catch (e) { observer = null; }

        return {
            tick: tick,
            flush: flush,
            stop: function () {
                root.clearInterval(timer);
                doc.removeEventListener("visibilitychange", onVisibility);
                root.removeEventListener("pagehide", leave);
                doc.removeEventListener("touchmove", onMove, true);
                doc.removeEventListener("touchend", onLift, true);
                doc.removeEventListener("touchcancel", onLift, true);
                doc.removeEventListener("click", onClick, true);
                if (observer) observer.disconnect();
                dropTap();
            },
        };
    }

    root.aorboStuckWatch = {
        pageOf: pageOf,
        deviceOf: deviceOf,
        browserOf: browserOf,
        start: function (opts) {
            // test browsers and robots are not people
            if (!root.document || (root.navigator.webdriver && !opts.send)) return null;
            try { return start(opts); } catch (e) { return null; }
        },
    };
})(window);
