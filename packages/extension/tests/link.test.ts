import { once } from "node:events";
import { mkdtempSync, rmSync } from "node:fs";
import { createServer } from "node:net";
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

test("passes the whole pairing payload on, as the QR carries it", async () => {
  const dir = mkdtempSync(join(tmpdir(), "cellpi-link-"));
  const payload = { v: 2, k: "key", p: 47821, h: ["cellpi.local"], id: "host", name: "mac" };
  const broker = createServer((socket) => {
    socket.write(JSON.stringify({ t: "pair_result", requestId: "one", qr: "█", payload }) + "\n");
  });
  const link = createLink(join(dir, "broker.sock"), () => {});
  try {
    broker.listen(join(dir, "broker.sock"));
    await once(broker, "listening");
    const received = new Promise((resolve) => link.onMessage(resolve));
    link.start(() => {});
    expect(await received).toMatchObject({ payload });
  } finally {
    link.close();
    broker.close();
    rmSync(dir, { recursive: true, force: true });
  }
});

test("never runs the broker with a compiled pi", () => {
  expect(nodePath("/usr/local/bin/node")).toBe("/usr/local/bin/node");
  expect(nodePath("/usr/local/bin/pi")).toBe("node");
});
