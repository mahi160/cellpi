# 60 — Select and copy assistant responses

- **Status:** ready-for-agent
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

- [ ] Code copies without fences or unintended formatting. Link actions expose the destination and require explicit user action. User bubbles and notices retain their behavior.
- [ ] Widget test text selection, multiline code clipboard content, a labelled HTTPS link and an unsupported scheme. Verify streaming replacement still updates the response.
- [ ] Pass `flutter analyze` and `flutter test` in `apps/mobile`.
