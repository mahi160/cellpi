import { defineConfig } from "vite-plus";

export default defineConfig({
  pack: {
    entry: { broker: "src/main.ts" },
    // Shipped inside the npm package.
    outDir: "../extension/dist",
    clean: true,
    format: "esm",
    target: "node22",
    fixedExtension: true,
    dts: false,
    shims: true,
    deps: { alwaysBundle: [/.*/], onlyBundle: false, onlyImport: [] },
  },
});
