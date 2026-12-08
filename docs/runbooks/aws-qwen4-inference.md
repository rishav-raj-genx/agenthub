# AWS Qwen4 inference (public pointer)

Operator runbook with live instance IDs, gateway routes, and recovery steps lives in the private overlay:

`agenthub-private/guidance/aws-qwen4-inference.md`

Public contracts only:

- Model catalog / gateway URL names: `registry/inference-providers.json`
- Gateway packaging: `scripts/daytona-inference/`
- Cloudflare is DNS for the public hostname; compute is AWS Spot behind that gateway

Do not put account IDs, EC2 instance IDs, SSM session names, or personal recovery procedures in this public file.
