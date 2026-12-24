# 60 — Select and copy assistant responses

- **Status:** done
- **Size:** S
- **Minimum model:** Luna / Haiku
- **Blocked by:** None (can start immediately)

## Goal

Select assistant text, copy code and deliberately act on links.

## Read first

- `docs/design.md` — focus on App screens; Security notes.
- MessageBubble and installed Markdown renderer behavior.

## Scope

Use existing platform capabilities. Offer to copy the actual URL if opening it needs a new dependency. Do not execute commands, fetch remote images or open arbitrary schemes. If the contract changes, update the design before implementation.

## Done when

- [x] Code copies without fences or unintended formatting. Link actions expose the destination and require explicit user action. User bubbles and notices retain their behavior.
- [x] Widget test text selection, multiline code clipboard content, a labelled HTTPS link and an unsupported scheme. Verify streaming replacement still updates the response.
- [x] Pass `flutter analyze` and `flutter test` in `apps/mobile`.

## Notes

The existing Markdown renderer uses the app's Material selection toolbar. Code copies without fences. Link dialogs expose the actual destination and offer explicit copying for supported web URLs, not opening. Widget tests cover clipboard content, both link paths and a replacement response. Analysis and all 87 tests passed.

Fixed later: copying failed while Pi was replying. Auto-follow moved the selected text away, and each update to a growing reply redrew it. Following now pauses while text is selected and the selected message holds its text until the selection ends (`test/chat_copy_test.dart`).

Fixed later: table cells, small headings and quote backgrounds took the Markdown renderer's light-theme defaults, unreadable in dark. Every Markdown style now comes from the app theme and wide tables scroll sideways (`test/markdown_contrast_test.dart`).
