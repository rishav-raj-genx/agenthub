// E2B template definition for media renders: agenthub-work-v1 plus Chromium, fonts and the Python imaging libraries.
// The film kit and fonts are not baked in; the media job copies them in with --tar so this stays reproducible from the repo.
import { Template } from 'e2b';

export const templateName = 'media-render-v1';

export const template = Template()
  .fromTemplate('agenthub-work-v1')
  .setUser('root')
  .setEnvs({ PLAYWRIGHT_BROWSERS_PATH: '/opt/pw' })
  .runCmd([
    'apt-get update && apt-get install -y fontconfig fonts-dejavu-core && rm -rf /var/lib/apt/lists/*',
    'pip install --break-system-packages pillow numpy',
    'npm install -g playwright@latest',
    'playwright install --with-deps chromium',
  ])
  .setUser('user');
