# On-demand compute lanes (mobile)

Portable ladder — full detail in coding-agent-dispatch `references/compute.md`.
Operator preference order and exclusions live only in the private overlay.

1. **Authorized Linux sandbox** for everything it can do (including Android-in-container).
2. Else **authorized overflow providers** — compare complete job cost.
3. **Mac/iOS:** ondemand-mac / funded CI for short jobs; compare authorized Mac reservations for longer work. See `mac.md`.
4. DNS/edge products are not Mac/mobile compute. Operator workstation is not the default heavy lane.
