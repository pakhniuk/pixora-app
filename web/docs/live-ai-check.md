# Live AI check

Date: November 5, 2026.

Sent two bundled sample images, `public/photos/lake.jpg` and `public/photos/mountain.jpg`, as JPEG previews no larger than 1024 pixels through the running Vite middleware at `/api/ai/best-shot`. No mocks, folder access, or Trash operation were used.

The app returned HTTP 503 after 0.41 seconds: “The AI service key was rejected. Check the server API key and model access.” The middleware maps an upstream 401 or 403 to this message. No recommendation was returned. This verifies the live failure path, not successful image comparison.

A valid server-side OpenAI credential with access to the configured model is required before repeating the check. Do not put credentials in this report or commit them.

## Credential recheck — November 5, 2026

A read-only authentication check against the OpenAI model-list endpoint returned HTTP 401 with error code `expired_secret_key`. No images were uploaded and no paid model request was made during this check. A replacement credential is required before a successful live photo comparison can be verified. The existing comparison result above remains a failed request, not proof of successful AI analysis.
