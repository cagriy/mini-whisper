# Bug 3: Meeting title generated in wrong language for English transcript

- **Severity:** medium — wrong title and a stray correction note in the summary on ~1 in 8 meetings; no data loss, fixed by hand with a rename
- **Filed:** 2026-12-07

## Description
A meeting with an English transcript got a generated title in Italian. Seen three times in the ~25 summaries since auto-titles shipped:

- 19 Nov 14:31 — Spanish title "Plataforma de IA: ruta a producción"; the summary kept a Spanish `##` heading and a "Correction: the write-up follows below in English." note.
- 2 Dec 09:14 — French title "Plateforme ACE, base de connaissances"; the summary kept a "Correction: …" note and a second `# ACE Platform and Knowledge Base` title.
- 7 Dec 09:15 — Italian title (renamed by hand to "AI Platform Planning"); the summary opens "Note: the transcript is in English, so the write-up is in English; the title line is therefore corrected below."

None of the transcripts contains non-English text.

## Expected behaviour
Title and write-up are in the transcript's language (here English), with no correction notes.

## Steps to reproduce
Intermittent; no deterministic repro.

1. Record an English meeting (all three cases were Defra / AI-platform meetings, AssemblyAI or Windows App/Herdr sources).
2. Let the summary run on stop.
3. Occasionally the `# ` title line comes back in Spanish, French or Italian.

## Screenshots
_None provided._

## Triage

**Summary of understanding:** The summary request asks for the title and write-up "in the language of the transcript" without naming it; the model, at low effort, sometimes picks a Romance language for the first line, then notices and adds a correction note.

**Probable affected area:** `Packages/MiniWhisperCore/Sources/MWMeetingPipeline/Summariser.swift:23` (`subjectRule`), `Packages/MiniWhisperCore/Sources/MWMeetingPipeline/FilingPrompt.swift:23` (`tagRule`, "whatever the transcript's language"), the user's `summary_prompt.txt` ("Answer in the language of the transcript"), `Packages/MiniWhisperCore/Sources/MWTranscription/AnthropicClient.swift:30` (`effort = "low"`). Likely.

**Initial hypothesis:** The request never states the transcript's language, and three instructions stress that it may not be English. The `# subject` line is the reply's first output, so the language is chosen before the model has settled what the transcript is in.

**Suggested next steps:**
- Detect the transcript language on device (`NLLanguageRecognizer`) and name it in the code-owned rules.
- Drop a subject whose detected language disagrees with the transcript's, keeping the default title.

## Resolution

- **Resolved:** 2026-12-07
- **Root cause:** `Summariser.subjectRule` (`Packages/MiniWhisperCore/Sources/MWMeetingPipeline/Summariser.swift:23`) and the prompt file asked for the title "in the language of the transcript" without naming it; the `# ` title is the first line of a low-effort reply, so the model sometimes committed to Spanish, French or Italian before noticing, then wrote a correction note. The three transcripts recognise as English at ≥ 0.99 and hold no non-English segment.
- **Fix:** new `TranscriptLanguage` (`Sources/MWMeetingPipeline/TranscriptLanguage.swift`, NaturalLanguage) recognises the segments' language at ≥ 0.7 confidence; `Summariser` opens the subject rule with "The transcript is in <Language>." and asks for the title in it, keeping the generic wording when no language is clear, and drops a title recognised at ≥ 0.9 as another language.
- **Verification:** `TranscriptLanguageTests` (English and Italian recognised, too little text unnamed, the three bad titles foreign, uncertain English titles not); `SummariserTests` `anItalianTranscriptIsNamedInTheSubjectRule`, `aTranscriptWithNoClearLanguageKeepsTheGenericSubjectRule`, `aSubjectInAnotherLanguageIsDroppedAndLeavesTheSummary`, plus the updated system-text tests. Full `swift test` and app `xcodebuild test` green. The model-side effect is probabilistic and shows only over later meetings.

**Lessons learned:**
- An instruction that refers to a property of the input ("the language of the transcript") without stating it leaves the model to settle it at the first token; state facts the code can compute.
- `NLLanguageRecognizer` is unreliable on short or repetitive strings ("words" ×13 reads as Dutch 0.96), so a title check needs a high threshold calibrated on real titles.

---
Filed via `/bug-submit` on 2026-12-07. To resolve, move this folder into `bugs/archive/`.
