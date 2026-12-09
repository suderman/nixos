// Keep chromium-agent's sign-ins from idling out: visit each site open in a tab with the
// browser's cookies, so the site sees a signed-in visit and may renew its session. No
// open tab reloads or navigates. A visit that lands on a sign-in page is logged, so a
// session that ended anyway shows in the journal.
// Usage: node keep-alive.mjs [PORT]
const port = process.argv[2] ?? "9222";
const signIn = /(^|[/._-])(log-?in|sign-?in|signon|auth|sso|sessions?\/new)([/._?-]|$)/i;

let targets;
try {
  const response = await fetch(`http://127.0.0.1:${port}/json/list`, { signal: AbortSignal.timeout(5000) });
  targets = await response.json();
} catch {
  console.log("chromium-agent is not running; nothing to touch");
  process.exit(0);
}

// One visit per site: the first tab of each origin.
const seen = new Set();
const tabs = targets.filter((t) => {
  if (t.type !== "page" || !/^https?:/.test(t.url)) return false;
  const origin = new URL(t.url).origin;
  if (seen.has(origin)) return false;
  seen.add(origin);
  return true;
});

// One CDP connection: send(method, params) answers with the result, or undefined after `ms`.
const connect = (url) =>
  new Promise((resolve) => {
    const ws = new WebSocket(url);
    let id = 0;
    const waiting = new Map();
    ws.onmessage = (event) => {
      const message = JSON.parse(event.data);
      waiting.get(message.id)?.(message);
    };
    const send = (method, params = {}, ms = 30_000) =>
      new Promise((answer) => {
        const my = ++id;
        const timer = setTimeout(() => (waiting.delete(my), answer(undefined)), ms);
        waiting.set(my, (message) => (clearTimeout(timer), waiting.delete(my), answer(message)));
        ws.send(JSON.stringify({ id: my, method, params }));
      });
    ws.onopen = () => resolve({ send, close: () => ws.close() });
    ws.onerror = () => resolve(undefined);
  });

const verdict = (status, url) => {
  const landed = new URL(url);
  const out = status === 401 || status === 403 || signIn.test(landed.hostname + landed.pathname);
  return out ? `signed out? ${status ?? ""} at ${landed.hostname}${landed.pathname}`.replace("?  at", "? at") : `ok ${status ?? ""}`.trim();
};

// A loaded tab fetches its own page in the background. A restored tab that was never
// shown has no page to ask, so the site is opened in a background tab and closed again.
const touch = async (tab, browser) => {
  const page = await connect(tab.webSocketDebuggerUrl);
  if (page) {
    const alive = await page.send("Runtime.evaluate", { expression: "1", returnByValue: true }, 5000);
    if (alive) {
      const message = await page.send("Runtime.evaluate", {
        expression: `fetch(location.href, { credentials: "include", cache: "no-store" })
          .then((r) => ({ status: r.status, url: r.url }), (e) => ({ error: String(e) }))`,
        awaitPromise: true,
        returnByValue: true,
      });
      page.close();
      const value = message?.result?.result?.value;
      if (!value) return "no answer";
      return value.error ? `failed: ${value.error}` : verdict(value.status, value.url);
    }
    page.close();
  }
  const opened = await browser.send("Target.createTarget", { url: tab.url, background: true });
  const targetId = opened?.result?.targetId;
  if (!targetId) return "could not open";
  await new Promise((r) => setTimeout(r, 15_000));
  const now = (await (await fetch(`http://127.0.0.1:${port}/json/list`)).json()).find((t) => t.id === targetId);
  await browser.send("Target.closeTarget", { targetId });
  return now ? `${verdict(undefined, now.url)} (opened)` : "closed itself";
};

const version = await (await fetch(`http://127.0.0.1:${port}/json/version`)).json();
const browser = await connect(version.webSocketDebuggerUrl);
let out = 0;
for (const tab of tabs) {
  const line = await touch(tab, browser);
  if (!line.startsWith("ok")) out++;
  console.log(`${new URL(tab.url).hostname}: ${line}`);
}
browser.close();
console.log(`touched ${tabs.length} sites, ${out} to check`);
