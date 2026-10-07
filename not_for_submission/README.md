# ⚠️ NOT FOR SUBMISSION

**Nothing in this folder is part of the assignment submission.**

Internal working notes and reference files, kept in git so the group can see them, but they must be
**excluded from the Ed code upload and from the Canvas report submission**.

| Item | What it is |
|---|---|
| `BOARD_AND_DEMO_GUIDE.md` | Step-by-step: VM + board setup and flashing, re-recording and retraining the vowels, the demo run-through and change-card map, troubleshooting. |
| `shiyao_audio/` | Audio front-end work in progress and its handover note. Verified files move to `home/rtl/audio/`, `home/tb/audio/`, `home/scripts/` and `home/data/` as they are brought in. |
| `mp2_reference/` | Mini-Project 2 (barcode reader) reference code. Not used by the A2 design. |
| `Shine & Sing Video Pipeline.html` | Notes on the video pipeline. |

## Why they must not be submitted

- None of it is RTL, a testbench, or a Quartus project file, so none belongs in the code listing.
- Some notes **name group members**. The report is anonymously marked: SIDs only, no names anywhere.

## Before submitting

```sh
git rm -r --cached not_for_submission        # drop from the Ed upload
```

or delete the folder from the submission copy. The rest of the repo, `home/` and the top-level
`README.md`, is what gets submitted.
