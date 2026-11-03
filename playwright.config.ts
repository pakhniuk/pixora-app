import { defineConfig, devices } from '@playwright/test';

// Tests own this port so they can never attach to a dev server already running on 5173.
const PORT = 5199;
const baseURL = `http://127.0.0.1:${PORT}`;

export default defineConfig({
  testDir: './tests',
  outputDir: './test-results/browser',
  fullyParallel: true,
  reporter: 'list',
  use: { baseURL, trace: 'retain-on-failure' },
  webServer: {
    command: `npm run dev -- --port ${PORT} --strictPort`,
    url: baseURL,
    reuseExistingServer: false,
  },
  projects: [
    {
      // Desktop Chromium emulating iPhone 13 metrics and user agent. This is not WebKit or Safari.
      name: 'chromium-iphone-13-emulation',
      use: { ...devices['iPhone 13'], defaultBrowserType: 'chromium' },
    },
  ],
});
