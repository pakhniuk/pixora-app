import { test as base, expect } from '@playwright/test';

// The test suite never spends real API quota. A test must explicitly mock AI
// responses and opt into automatic analysis when it is exercising that flow.
export const test = base.extend<{ protectAi: void }>({
  protectAi: [
    async ({ page }, use) => {
      await page.addInitScript(() => {
        if (localStorage.getItem('pixora-auto-ai-v1') === null)
          localStorage.setItem('pixora-auto-ai-v1', 'off');
      });
      await page.route('**/api/folders/status', route =>
        route.fulfill({ json: { available: false } }),
      );
      await page.route('**/api/folders/connect', route =>
        route.fulfill({
          status: 403,
          json: { error: 'Native folder dialogs are disabled in tests.' },
        }),
      );
      await page.route('**/api/ai/status', route =>
        route.fulfill({ json: { configured: false, provider: 'OpenAI', model: 'test-model' } }),
      );
      await page.route('**/api/ai/best-shot', route =>
        route.fulfill({
          status: 503,
          json: { error: 'AI is disabled in tests unless explicitly mocked.' },
        }),
      );
      await use();
    },
    { auto: true },
  ],
});

export { expect };
