import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { expect, test } from "vite-plus/test";
import { createLink } from "../src/link.ts";

test("starts a broker when nothing is listening", async () => {
  const dir = mkdtempSync(join(tmpdir(), "cellpi-link-"));
  let link: ReturnType<typeof createLink> | undefined;
  try {
    const started = await new Promise<string>((resolve) => {
      link = createLink(join(dir, "broker.sock"), resolve);
      link.start(() => {});
    });
    expect(started).toBe(dir);
  } finally {
    link?.close();
    rmSync(dir, { recursive: true, force: true });
  }
});
