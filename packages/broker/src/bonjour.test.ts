import { EventEmitter } from "node:events";
import { expect, test, vi } from "vite-plus/test";
import { startBonjour } from "./bonjour.ts";

class Advertiser extends EventEmitter {
  kill = vi.fn(() => {
    this.emit("close");
    return true;
  });
}

test("retries once per failed advertiser and stops retrying after recovery", () => {
  vi.useFakeTimers();
  const log = vi.spyOn(console, "error").mockImplementation(() => {});
  const first = new Advertiser();
  const second = new Advertiser();
  const running = new Advertiser();
  const spawn = vi
    .fn(() => running)
    .mockReturnValueOnce(first)
    .mockImplementationOnce(() => {
      throw new Error("sensitive failure detail");
    })
    .mockReturnValueOnce(second);
  const stop = startBonjour(47821, spawn);
  try {
    expect(spawn).toHaveBeenCalledWith(
      "/usr/bin/dns-sd",
      ["-R", "fluorine", "_fluorine._tcp", "local", "47821"],
      { stdio: "ignore" },
    );
    first.emit("error", new Error("sensitive failure detail"));
    first.emit("close");
    vi.advanceTimersByTime(4_999);
    expect(spawn).toHaveBeenCalledTimes(1);
    vi.advanceTimersByTime(1);
    expect(spawn).toHaveBeenCalledTimes(2);
    vi.advanceTimersByTime(5_000);
    expect(spawn).toHaveBeenCalledTimes(3);

    second.emit("exit", 1);
    second.emit("close", 1);
    vi.advanceTimersByTime(15_000);
    expect(spawn).toHaveBeenCalledTimes(4);
    expect(log.mock.calls).toEqual(
      Array.from({ length: 3 }, () => ["Bonjour advertising stopped; retrying in 5 seconds."]),
    );

    stop();
    vi.advanceTimersByTime(15_000);
    expect(running.kill).toHaveBeenCalledTimes(1);
    expect(spawn).toHaveBeenCalledTimes(4);
  } finally {
    stop();
    log.mockRestore();
    vi.useRealTimers();
  }
});

test("shutdown cancels a pending advertiser restart", () => {
  vi.useFakeTimers();
  const log = vi.spyOn(console, "error").mockImplementation(() => {});
  const child = new Advertiser();
  const spawn = vi.fn(() => child);
  const stop = startBonjour(47821, spawn);
  try {
    child.emit("close", 1);
    stop();
    vi.advanceTimersByTime(15_000);
    expect(spawn).toHaveBeenCalledTimes(1);
    expect(child.kill).not.toHaveBeenCalled();
  } finally {
    stop();
    log.mockRestore();
    vi.useRealTimers();
  }
});
