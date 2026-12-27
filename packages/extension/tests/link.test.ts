import { once } from "node:events";
import { mkdtempSync, rmSync } from "node:fs";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { expect, test, vi } from "vite-plus/test";
import { createLink } from "../src/link.ts";
import { nodePath } from "../src/start-broker.ts";

test("starts a broker once a minute while nothing is listening, and reports why it failed", async () => {
  // Only the clock is faked; the socket errors are real.
  vi.useFakeTimers({ toFake: ["Date", "setTimeout", "clearTimeout"] });
  const dir = mkdtempSync(join(tmpdir(), "cellpi-link-"));
  const start = vi.fn((_: string, report: (problem: string) => void) => report("no node"));
  const link = createLink(join(dir, "broker.sock"), start);
  // A failed connection ends by scheduling the next one.
  const failed = async () => {
    while (vi.getTimerCount() === 0) await new Promise((done) => setImmediate(done));
  };
  try {
    link.start(() => {});
    await failed();
    expect(await link.ready(1_000)).toBe(false);
    expect(link.problem).toBe("no node");
    expect(start).toHaveBeenCalledTimes(1);
    expect(start.mock.calls[0][0]).toBe(dir);

    const began = Date.now();
    while (Date.now() - began < 55_000) {
      await vi.advanceTimersToNextTimerAsync();
      await failed();
    }
    expect(start).toHaveBeenCalledTimes(1);
    await vi.advanceTimersToNextTimerAsync();
    await failed();
    expect(Date.now() - began).toBe(60_000);
    expect(start).toHaveBeenCalledTimes(2);
  } finally {
    link.close();
    vi.useRealTimers();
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
