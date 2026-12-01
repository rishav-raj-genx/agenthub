# media-render-v1

E2B template for film renders: `agenthub-work-v1` plus fontconfig, DejaVu fonts, Pillow, NumPy, Playwright and Chromium (8 vCPU, 8 GiB, 20 GiB free disk).

- `template.mjs` defines it with the `e2b` SDK Template API (2.67.1). `build.mjs` builds it; `E2B_API_KEY` is read from the environment only.
- The film kit and fonts are copied in by the media job with `--tar`, not baked in, so the template stays reproducible from this repo.
- Builds only on the owner's explicit run. Nothing here builds on commit or in CI.
- `fromTemplate('agenthub-work-v1')` may need the team prefix (unverified).
- Use: `node scripts/e2b-run.mjs --owner <project> --template media-render-v1 ...` (see `packages/media-studio/skills/finish/references/render-lanes.md`). The measured result is recorded in `kit/FAST-LANE.md` of the founder-prep workspace; until then unproven.
