// Build the media-render-v1 template. Run only on the owner's explicit request.
// Usage: E2B_API_KEY=... node build.mjs   (the key is read from the environment only, never printed)
import { Template, defaultBuildLogger } from 'e2b';
import { template, templateName } from './template.mjs';

if (!process.env.E2B_API_KEY) {
  console.error('E2B_API_KEY is not set');
  process.exit(2);
}
await Template.build(template, templateName, {
  cpuCount: 8,
  memoryMB: 8192,
  minFreeDiskMb: 20480,
  onBuildLogs: defaultBuildLogger(),
});
console.log(`built ${templateName}`);
