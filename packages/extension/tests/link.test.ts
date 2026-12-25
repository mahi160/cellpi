import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { expect, test, vi } from "vite-plus/test";
import { createLink } from "../src/link.ts";
import { nodePath } from "../src/start-broker.ts";

test("starts a broker once when nothing is listening, and reports why it failed", async () => {
  const dir = mkdtempSync(join(tmpdir(), "cellpi-link-"));
  const start = vi.fn((_: string, report: (problem: string) => void) => report("no node"));
  const link = createLink(join(dir, "broker.sock"), start);
  try {
    link.start(() => {});
    expect(await link.ready(1_000)).toBe(false);
    expect(link.problem).toBe("no node");
    // Retries within the minute connect again without starting another.
    await new Promise((done) => setTimeout(done, 600));
    expect(start).toHaveBeenCalledTimes(1);
    expect(start.mock.calls[0][0]).toBe(dir);
  } finally {
    link.close();
    rmSync(dir, { recursive: true, force: true });
  }
});

test("never runs the broker with a compiled pi", () => {
  expect(nodePath("/usr/local/bin/node")).toBe("/usr/local/bin/node");
  expect(nodePath("/usr/local/bin/pi")).toBe("node");
});
