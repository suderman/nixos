// Keep chromium-agent's sign-ins from idling out: visit each site open in a tab with the
// browser's cookies, so the site sees a signed-in visit and may renew its session. No
// open tab reloads or navigates. A visit that lands on a sign-in page is logged, so a
// session that ended anyway shows in the journal.
//
// A site that warns on two visits in a row gets one fresh look: its front page in a
// temporary background tab. Only a site that fails that too becomes an incident in the
// state file, which June reads. It holds origins, kinds and times, never a path or page
// text. A later fresh look that finds the site signed in ends the incident.
// Usage: node keep-alive.mjs [PORT] [STATE_FILE] [SETTLE_MS]
import { mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";

const port = process.argv[2] ?? "9222";
const stateFile = process.argv[3];
const settle = Number(process.argv[4] ?? 15_000);
const REPEATED = 2;
const KEEP_DAYS = 30;
const signIn = /(^|[/._-])(log-?in|sign-?in|signon|auth|sso|sessions?\/new)([/._?-]|$)/i;
// A tab in the middle of something: its site is left alone.
const action = /(^|[/._?&=#-])(log-?out|sign-?out|delete|remove|confirm|verify|reset|checkout|pay|payments?|transfer|submit|unsubscribe|invite|callback|authorize|consent|challenge|captcha)([/._?&=#-]|$)|[?&#](code|token|ticket|otp|key|sig|signature|password)=/i;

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
// `listen` hears the events.
const connect = (url, listen) =>
  new Promise((resolve) => {
    const ws = new WebSocket(url);
    let id = 0;
    const waiting = new Map();
    ws.onmessage = (event) => {
      const message = JSON.parse(event.data);
      if (message.id === undefined) listen?.(message);
      else waiting.get(message.id)?.(message);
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

// What a visit found: ok, signed-out, or unverified when it cannot tell.
const unverified = (line) => ({ kind: "unverified", line });
const isSignIn = (url) => signIn.test(new URL(url).hostname + new URL(url).pathname);
const verdict = (status, url) => {
  const out = status === 401 || status === 403 || isSignIn(url);
  const at = `${status ?? ""} at ${new URL(url).hostname}`.trim();
  return out ? { kind: "signed-out", line: `signed out? ${at}` } : { kind: "ok", line: `ok ${status ?? ""}`.trim() };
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
      if (!value) return unverified("no answer");
      return value.error ? unverified(`failed: ${value.error}`) : verdict(value.status, value.url);
    }
    page.close();
  }
  const opened = await browser.send("Target.createTarget", { url: tab.url, background: true });
  const targetId = opened?.result?.targetId;
  if (!targetId) return unverified("could not open");
  await new Promise((r) => setTimeout(r, settle));
  const now = (await (await fetch(`http://127.0.0.1:${port}/json/list`)).json()).find((t) => t.id === targetId);
  await browser.send("Target.closeTarget", { targetId });
  if (!now) return unverified("closed itself");
  const found = verdict(undefined, now.url);
  return { ...found, line: `${found.line} (opened)` };
};

// Runs in the temporary tab. Only these booleans and the address come back, and neither is logged.
const look = `(() => {
  const shown = (e) => e.checkVisibility({ visibilityProperty: true, opacityProperty: true }) && e.getClientRects().length > 0;
  const some = (selector, test) => [...document.querySelectorAll(selector)].some((e) => shown(e) && test(e));
  const label = (e) => (e.innerText || e.value || e.getAttribute("aria-label") || "").replace(/\\s+/g, " ").trim();
  const text = document.body?.innerText.trim() ?? "";
  return {
    url: location.href,
    blank: text === "",
    challenge: /\\b(just a moment|verify (that )?you are (a )?human|are you a robot|captcha|unusual traffic|checking your browser|security check)\\b/i.test(document.title + " " + text.slice(0, 5000)),
    prompt: some("input[type=password]", () => true)
      || some("a, button, [role=button], input[type=submit]", (e) => /^(log|sign)[ -]?in( (to|with|using|via|or|here|now)\\b.*| ?[/|].*)?$/i.test(label(e))),
  };
})()`;

// The fresh look: a plain GET of the site's front page, never the tab's own address. A 200
// proves nothing by itself, so "ok" needs a drawn page of that site that does not ask for a
// sign-in. Anything unclear is unverified.
const recheck = async (tab, browser) => {
  const { origin, username, password } = new URL(tab.url);
  if (username || password || action.test(tab.url.slice(origin.length))) return { kind: "skipped", line: "skipped, its tab is in the middle of something" };
  const opened = await browser.send("Target.createTarget", { url: "about:blank", background: true });
  const targetId = opened?.result?.targetId;
  if (!targetId) return { kind: "skipped", line: "skipped, no tab opened" };
  let page;
  try {
    let frame;
    let status;
    page = await connect(`ws://127.0.0.1:${port}/devtools/page/${targetId}`, ({ method, params }) => {
      if (method === "Network.responseReceived" && params.type === "Document" && params.frameId === frame) status = params.response.status;
    });
    if (!page) return { kind: "skipped", line: "skipped, no tab opened" };
    frame = (await page.send("Page.getFrameTree"))?.result?.frameTree.frame.id;
    await page.send("Network.enable");
    const went = await page.send("Page.navigate", { url: `${origin}/` });
    if (!went?.result || went.result.errorText) return unverified("did not load");
    await new Promise((r) => setTimeout(r, settle));
    const seen = (await page.send("Runtime.evaluate", { expression: look, returnByValue: true }, 5000))?.result?.result?.value;
    if (!seen || !/^https?:/.test(seen.url)) return unverified("no answer");
    if (status === 401 || isSignIn(seen.url)) return { kind: "signed-out", line: "signed out" };
    if (seen.challenge) return { ...unverified("met a challenge"), challenge: true };
    if (status === undefined || status >= 400) return unverified(`answered ${status ?? "nothing"}`);
    if (seen.prompt) return { kind: "signed-out", line: "signed out" };
    if (new URL(seen.url).origin !== origin) return unverified("went to another site");
    return seen.blank ? unverified("drew nothing") : { kind: "ok", line: "signed in" };
  } finally {
    page?.close();
    await browser.send("Target.closeTarget", { targetId });
  }
};

const load = () => {
  try {
    const { sites } = JSON.parse(readFileSync(stateFile, "utf8"));
    return sites && typeof sites === "object" ? sites : {};
  } catch (error) {
    if (error.code !== "ENOENT") console.log("the state file is unreadable; starting over");
    return {};
  }
};

// One site's record after this visit, or undefined once there is nothing to remember.
const judge = async (tab, found, before, browser) => {
  const now = new Date().toISOString();
  const { incident } = before ?? {};
  if (found.kind === "ok" && !incident) return undefined;
  const site = { ...before, seen: now, warnings: found.kind === "ok" ? 0 : (before?.warnings ?? 0) + 1 };
  if (!incident && site.warnings < REPEATED) return site;
  // A challenge is not tried again until the site answers by itself.
  if (incident?.challenge && found.kind !== "ok") return site;
  const fresh = await recheck(tab, browser);
  console.log(`${new URL(tab.url).hostname}: fresh look: ${fresh.line}`);
  if (fresh.kind === "ok") return undefined;
  if (fresh.kind === "skipped") return site;
  // A known sign-out stays one when a later look cannot tell.
  const kind = incident?.kind === "signed-out" ? "signed-out" : fresh.kind;
  return { ...site, incident: { kind, since: incident?.since ?? now, ...(fresh.challenge ? { challenge: true } : {}) } };
};

const version = await (await fetch(`http://127.0.0.1:${port}/json/version`)).json();
const browser = await connect(version.webSocketDebuggerUrl);
const visits = [];
for (const tab of tabs) {
  const found = await touch(tab, browser);
  visits.push({ tab, found });
  console.log(`${new URL(tab.url).hostname}: ${found.line}`);
}
console.log(`touched ${tabs.length} sites, ${visits.filter((v) => v.found.kind !== "ok").length} to check`);

if (stateFile && tabs.length > 1 && visits.every((v) => v.found.kind === "unverified")) {
  console.log("no site answered, so the network is likely down; counting none of it");
} else if (stateFile) {
  const sites = load();
  for (const { tab, found } of visits) {
    const { origin } = new URL(tab.url);
    const site = await judge(tab, found, sites[origin], browser);
    if (site) sites[origin] = site;
    else delete sites[origin];
  }
  // A site whose tab is gone keeps its record for a while, so a closed tab does not start a second incident.
  for (const [origin, site] of Object.entries(sites))
    if (!(Date.now() - Date.parse(site?.seen) < KEEP_DAYS * 86_400_000)) delete sites[origin];
  if (!(await browser.send("Browser.getVersion", {}, 5000))) {
    console.log("chromium-agent went away; counting none of it");
    process.exit(0);
  }
  mkdirSync(dirname(stateFile), { recursive: true, mode: 0o700 });
  writeFileSync(`${stateFile}.tmp`, `${JSON.stringify({ sites })}\n`, { mode: 0o600 });
  renameSync(`${stateFile}.tmp`, stateFile);
}
browser.close();
