# QC-08 accessibility and usability acceptance

V4 UX-08–11 covers feedback, field labels, keyboard and screen-reader interaction, contrast, 44 × 44 targets, 200% text size, and the 360, 390, 768, 1280 and 1440 px layout checkpoints. UX-14 calls for five representative participants and an initial target of four completing search, first contact, and request submission unaided.

## Platform checks

| Target | Required manual evidence | Status |
|---|---|---|
| Android | TalkBack and large font on a supported physical device. Check headings, navigation, search, directory, Community, consent, and message status. | Pending |
| iOS | VoiceOver and Dynamic Type on a supported physical device. Repeat in Arabic and English. | Pending |
| Desktop web | Keyboard-only navigation and a supported screen reader such as NVDA with Edge. Check visible focus, dialog escape and focus return, browser back, 200% zoom, and error recovery. | Pending |
| Native desktop if approved for public release | Run the matching platform screen reader on the packaged application and repeat the core flows. Record the platform and reader versions. | Pending release-target confirmation |

Run the checks with synthetic records in the isolated environment. Check that announcements and focus order are meaningful, protected importer fields are absent from the accessible tree, and locked or revoked conversations clear their protected content. Record platform, app revision, viewport, text scale, language, actual outcome, and screenshot or short reproduction steps for each failure.

## Five-person study

Use five consenting representatives across buyer, supplier, and logistics workflows. Give each participant these tasks without coaching: find a company or product using a filter, request contact through an eligible fixture, and submit a synthetic purchase or freight request. Record completion and assistance separately for each task, then apply the V4 four-of-five target. Use fixture identities and redact any participant information from shared evidence.

Automated evidence records 10 Community keyboard and accessible-label checks across Arabic and English at 200% text and all five V4 widths. The full Flutter run passed 220 tests. Manual screen-reader and participant results remain pending. The isolated live workflows and container-dependent checks are tracked in [QC-09](QC09_DEFERRED_ACCEPTANCE.md).
