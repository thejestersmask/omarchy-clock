import test from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const Model = require("../Model.js");

test("isValidTimezone accepts valid IANA zones and rejects unsafe strings", () => {
  assert.equal(Model.isValidTimezone("America/New_York"), true);
  assert.equal(Model.isValidTimezone("Etc/GMT+5"), true);
  assert.equal(Model.isValidTimezone("America/Argentina/Buenos_Aires"), true);
  assert.equal(Model.isValidTimezone(""), false);
  assert.equal(Model.isValidTimezone("../etc/passwd"), false);
  assert.equal(Model.isValidTimezone("/America/New_York"), false);
  assert.equal(Model.isValidTimezone("America/New_York; rm -rf /"), false);
  assert.equal(Model.isValidTimezone("A".repeat(65)), false);
});

test("parseGeoResponse parses tzupdate output, JSON payloads, and neutralizes markup-shaped names", () => {
  assert.deepEqual(
    Model.parseGeoResponse("America/Santiago\n"),
    { name: "", timezone: "America/Santiago" }
  );

  const ok = Model.parseGeoResponse(JSON.stringify({
    name: "New York City",
    timezone: "America/New_York"
  }));
  assert.deepEqual(ok, { name: "New York City", timezone: "America/New_York" });

  const xss = Model.parseGeoResponse(JSON.stringify({
    name: '<img src="https://example.invalid/tracker"> <b>Tokyo</b>\n',
    timezone: "Asia/Tokyo"
  }));
  assert.equal(xss.timezone, "Asia/Tokyo");
  assert.equal(xss.name.includes("<"), false);
  assert.equal(xss.name.includes(">"), false);
  assert.equal(xss.name.includes("\n"), false);

  const badTz = Model.parseGeoResponse(JSON.stringify({
    name: "Bad",
    timezone: "$(whoami)"
  }));
  assert.equal(badTz.timezone, "");
});

test("parseOffsetMinutes and parseTzProbe parse timedatectl/date probe output", () => {
  assert.equal(Model.parseOffsetMinutes("-0500"), -300);
  assert.equal(Model.parseOffsetMinutes("+0530"), 330);
  assert.equal(Model.parseOffsetMinutes("+0000"), 0);
  assert.equal(Model.parseOffsetMinutes("invalid"), null);

  const probed = Model.parseTzProbe(
    "SYSTEM|America/New_York\n" +
    "America/New_York|EST|-0500\n" +
    "America/Los_Angeles|PST|-0800\n"
  );
  assert.equal(probed.systemZone, "America/New_York");
  assert.deepEqual(probed.zones["America/New_York"], {
    id: "America/New_York",
    abbr: "EST",
    offsetMinutes: -300
  });
  assert.deepEqual(probed.zones["America/Los_Angeles"], {
    id: "America/Los_Angeles",
    abbr: "PST",
    offsetMinutes: -480
  });
});

test("tzProbeCommand passes location timezone safely as positional argv", () => {
  const cmd = Model.tzProbeCommand("Asia/Tokyo");
  assert.equal(cmd[0], "bash");
  assert.equal(cmd[1], "-c");
  assert.equal(cmd[4], "Asia/Tokyo");
  assert.equal(cmd[2].includes("Asia/Tokyo"), false);
  assert.equal(cmd[2].includes("/usr/share/zoneinfo/"), true);
  assert.equal(cmd[2].includes('TZ=":$1"'), true);

  const unsafeCmd = Model.tzProbeCommand("Asia/Tokyo; id");
  assert.equal(unsafeCmd[4], "");
});

test("zoneWallParts shifts UTC epoch accurately across day boundaries", () => {
  // 2027-01-01T19:15:30Z -> 14:15:30 in EST (-0500), 04:15:30 Jan 2 in JST (+0900)
  const epochMs = Date.UTC(2027, 0, 1, 19, 15, 30);
  const est = Model.zoneWallParts(epochMs, -300);
  assert.deepEqual(est, {
    year: 2027, month: 0, day: 1, weekday: 5, hour: 14, minute: 15, second: 30
  });

  const jst = Model.zoneWallParts(epochMs, 540);
  assert.deepEqual(jst, {
    year: 2027, month: 0, day: 2, weekday: 6, hour: 4, minute: 15, second: 30
  });
});

test("formatLineWithAbbr appends abbr only for time formats and respects toggle", () => {
  assert.equal(Model.formatLineWithAbbr("Friday 14:15", "EST", true, "dddd HH:mm"), "Friday 14:15 EST");
  assert.equal(Model.formatLineWithAbbr("Friday 14:15", "EST", false, "dddd HH:mm"), "Friday 14:15");
  assert.equal(Model.formatLineWithAbbr("1 January W01 2027", "EST", true, "d MMMM 'W'ww yyyy"), "1 January W01 2027");
});

test("stackedClockTooltip formats both timezones and neutralizes markup-shaped input", () => {
  const tip = Model.stackedClockTooltip(
    "Location",
    '<img src="https://example.invalid/x"> SF',
    "America/Los_Angeles",
    "Friday 11:15 PST",
    "System",
    "America/New_York",
    "Friday 14:15 EST",
    "Right-click to change format"
  );
  assert.equal(tip.includes("<"), false);
  assert.equal(tip.includes(">"), false);
  assert.match(tip, /Location \(.*America\/Los_Angeles\): Friday 11:15 PST/);
  assert.match(tip, /System \(America\/New_York\): Friday 14:15 EST/);
  assert.match(tip, /Right-click to change format/);
});

test("splitClockFormat cleanly separates date and time across all clock presets", () => {
  assert.deepEqual(Model.splitClockFormat("ddd d MMM HH:mm"), {
    dateFormat: "ddd d MMM",
    timeFormat: "HH:mm",
    splittable: true
  });
  assert.deepEqual(Model.splitClockFormat("ddd d MMM h:mm AP"), {
    dateFormat: "ddd d MMM",
    timeFormat: "h:mm AP",
    splittable: true
  });
  assert.deepEqual(Model.splitClockFormat("dddd HH:mm"), {
    dateFormat: "dddd",
    timeFormat: "HH:mm",
    splittable: true
  });
  assert.deepEqual(Model.splitClockFormat("yyyy-MM-dd HH:mm"), {
    dateFormat: "yyyy-MM-dd",
    timeFormat: "HH:mm",
    splittable: true
  });
  assert.deepEqual(Model.splitClockFormat("HH:mm"), {
    dateFormat: "",
    timeFormat: "HH:mm",
    splittable: true
  });
  assert.deepEqual(Model.splitClockFormat("d MMMM 'W'ww yyyy"), {
    dateFormat: "d MMMM 'W'ww yyyy",
    timeFormat: "",
    splittable: true
  });
  assert.deepEqual(Model.splitClockFormat("AP h:mm dddd"), {
    dateFormat: "dddd",
    timeFormat: "AP h:mm",
    splittable: true
  });
});

test("sameCalendarDay compares year/month/day independently of time", () => {
  assert.equal(
    Model.sameCalendarDay({ year: 2027, month: 0, day: 1, hour: 16 }, { year: 2027, month: 0, day: 1, hour: 14 }),
    true
  );
  assert.equal(
    Model.sameCalendarDay({ year: 2027, month: 0, day: 2, hour: 4 }, { year: 2027, month: 0, day: 1, hour: 14 }),
    false
  );
});
