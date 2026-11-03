import { defineConfig, loadEnv } from 'vite';
import react from '@vitejs/plugin-react';
import { aiPlugin } from './server/ai';
import { folderPlugin } from './server/folders';

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), 'OPENAI_');
  return { server: { fs: { deny: ['.env', '.env.*', '*.{crt,pem}', '**/.git/**', '**/.pixora-local/**'] } }, plugins: [react(), folderPlugin(), aiPlugin({ apiKey: process.env.OPENAI_API_KEY || env.OPENAI_API_KEY || '', model: process.env.OPENAI_VISION_MODEL || env.OPENAI_VISION_MODEL || 'gpt-5.6-terra' })] };
});
