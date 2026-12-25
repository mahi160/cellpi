import { BorderedLoader } from "@earendil-works/pi-coding-agent";
import { expect, test } from "vite-plus/test";
import { waitsForAnswer } from "../src/questions.ts";

test("only components that wait for an answer are reported", () => {
  const dialog = {};
  const loader: unknown = Object.create(BorderedLoader.prototype);
  const blocked = { blocked: { kind: "question" as const, message: "Pick one" } };
  expect(waitsForAnswer(dialog, undefined)).toBe(true);
  expect(waitsForAnswer(dialog, { overlay: true })).toBe(false);
  expect(waitsForAnswer(loader, undefined)).toBe(false);
  expect(waitsForAnswer(dialog, { overlay: true, ...blocked })).toBe(true);
});
