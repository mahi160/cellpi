import { expect, test } from "vite-plus/test";
import { launchAgentPlist, systemdUnit } from "./service.ts";
import { isNewer } from "./version.ts";

test("writes service files that restart only after a failure", () => {
  const plist = launchAgentPlist("/n & o/node", "/b/broker.mjs", "/l.log");
  expect(plist).toContain("<string>/n &amp; o/node</string>");
  expect(plist).toMatch(/<key>SuccessfulExit<\/key>\s*<false\/>/);
  const unit = systemdUnit('/a b/$x/50%/"node"', "/b/broker.mjs");
  expect(unit).toContain('ExecStart="/a b/$$x/50%%/\\"node\\"" "/b/broker.mjs" run');
  expect(unit).toContain("Restart=on-failure");
});

test("replaces only an older broker", () => {
  expect(isNewer("0.10.0", "0.9.9")).toBe(true);
  expect(isNewer("1.0.0", "1.0.0")).toBe(false);
  expect(isNewer("0.9.0", "1.0.0")).toBe(false);
});
