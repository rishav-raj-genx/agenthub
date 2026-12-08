# On-demand compute lanes

1. **E2B** for everything possible (incl. Android-in-container).
2. Else **Daytona or AWS** — whichever costs less for the job.
3. **Mac/iOS:** ondemand-mac vendors for short jobs; Daytona Mac vs AWS Mac = cheaper wins (owner OK for 24h hosts). See `mac.md`.
4. **Cloudflare = DNS only.** No DigitalOcean/forge. No local VMs/WSL/Docker.

Full ladder: coding-agent-dispatch `references/compute.md`.
