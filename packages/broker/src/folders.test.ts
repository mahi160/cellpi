import { mkdirSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { expect, test } from "vite-plus/test";
import { createFolders } from "./folders.ts";

test("searches folders under home, preferring names and recent ones", async () => {
  const home = mkdtempSync(join(tmpdir(), "cellpi-folders-"));
  try {
    const hidden = [".cache/api", "node_modules/api"];
    for (const path of ["code/api", "code/web", "api-notes/drafts", ...hidden]) {
      mkdirSync(join(home, path), { recursive: true });
    }
    const folders = createFolders({ stateDir: home, home });
    const found = ["~/api-notes", "~/code/api", "~/api-notes/drafts"];
    expect(await folders.search("api")).toEqual(found);
    expect(await folders.search("cd wb")).toEqual(["~/code/web"]);
    folders.remember(join(home, "code/web"));
    expect((await createFolders({ stateDir: home, home }).search(""))[0]).toBe("~/code/web");
    expect((await folders.search("~/code/"))[0]).toBe("~/code");
  } finally {
    rmSync(home, { recursive: true, force: true });
  }
});
