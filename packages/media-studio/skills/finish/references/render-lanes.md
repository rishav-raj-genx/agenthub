# Render lane
Renders and encodes go to E2B first, then Daytona when E2B cannot do the work. Windows-only screen capture stays local; headless browser and desktop capture goes to E2B (see Capture below). Report the lane, the box size, the minutes and the job's cost.

Use `node <AgentHub>/scripts/e2b-run.mjs --owner <project> --template media-render-v1` (8 vCPU, Chromium, fonts and the tools above; defined in `ci/e2b-templates/media-render-v1/`). Measured 2026-12-01: ABACare ch05 (830 s film) renders in 215 s on one `media-render-v1` box against 270 s on `agenthub-work-v1`, and in 91 to 111 s fanned over six segments plus an audio box (about 3x). Use 4 ffmpeg workers per 8 GiB box; 8 were OOM-killed. The sandbox is deleted when the command ends. In the personal workspace run it through `pwsh -NoProfile -File C:/Repos/shmindmaster/agenthub-private/scripts/e2b-run.ps1` (same arguments), which resolves the key from 1Password. A Daytona v1 snapshot and driver is the fallback when E2B cannot meet the workload.

1. `node scripts/pack-render-bundle.mjs <job>/render` copies `render-program.mjs` and every module it loads.
2. Pack the job's props, public assets and the bundle into one tar file (no credentials, customer data or PHI), or upload a directory in one step with `--tar <localdir>=<remotedir>`.
3. Render, and pull the file back with a hash check:
   `node <AgentHub>/scripts/e2b-run.mjs --owner <project> --template <template> --minutes 60 --put job.tar=/home/user/job.tar --get /home/user/job/out.mp4=<job>/out/candidate.mp4 --script render.sh`
   where `render.sh` unpacks the tar to `/home/user/job`, runs `npm ci` in `packages/media-studio/kit`, then
   `node /home/user/job/render/scripts/render-program.mjs --kit <kit> --composition <Name> --props <props> --out /home/user/job/out.mp4 --voice-seconds <n> --cli <remotion-cli.js>`.
   `--get` checks the sha256 and size of each download and retries up to 3 times. The command sends the committed revision only. A kit change that is not committed is not on the box.
4. Master loudness and mux as before (`Finish-Media.ps1`).

Split a long program across boxes by scene and join the parts; each part is accepted only when its hash matches. Segment fan-out is one box per segment: `--fanout jobs.json` with `{"jobs":[{"name","script","get":["remote=local"],"put":[..],"tar":[..]}]}` (at most `--concurrency` boxes, default 8). The `FANOUT` summary line prints the sha256 of each download. Segment fan-out is proven on E2B (see the measured result above; the film kit's own `fanout.py` is the reference driver). A job that already has a Daytona v1 snapshot and driver may keep using it as the fallback.

The kit's Briefing composition was rendered this way on 2026-11-24 (90 frames at 1600x1000 in 3 s on 8 cores). A full program with narration and product clips has not been.

Screen-stage runs (`kit/screencast/render-stage.mjs`) use the same lane: one WebGL2 pass per frame, `--gl=swangle` on a box with no GPU, 60 fps. Measured 2026-11-25 on 8 vCPU: 432 frames at 1920x1080 in about 90 s. Capture and gates run on the box too (`tests/fixtures/screen-stage/proof-box.sh` is the whole proof; it was proven on a Daytona box).

## Capture
Windows-only screen capture (a desktop app that exists only on the owner's PC) stays local. Headless browser and desktop capture goes to an E2B lane: Xvfb, headed Chromium and ffmpeg `x11grab`. Proven 2026-12-01 on `agenthub-work-v1`: 1920x1080, 30 fps, 150 frames in 5 s, hash-checked download, 51 s including installing Xvfb and Chromium (a baked template removes the install). Not proven: a recording of the real product stack, cursor overlay and audio sync.

If E2B is unavailable, use Daytona, then report the blocker. Do not start a droplet or VM, and do not render on this PC.
