import { createHash } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import { viteSingleFile } from 'vite-plugin-singlefile'

// The desktop view only loads this document. Even an injected inline script
// must not acquire access to the desktop bridge.
export default defineConfig({
  base: './',
  plugins: [
    react(),
    viteSingleFile(),
    {
      name: 'uessh-offline-csp',
      apply: 'build',
      enforce: 'post',
      generateBundle: {
        order: 'post',
        handler(_, bundle) {
          const asset = bundle['index.html']
          if (!asset || asset.type !== 'asset') this.error('Expected a single HTML asset')
          const html = String(asset.source).replace(/\r\n?/g, '\n')
          const scripts = [...html.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/g)]
          if (!scripts.length || scripts.some((m) => !m[1].trim())) this.error('External script in Arc UI')
          const hashes = scripts.map(
            (m) => "'sha256-" + createHash('sha256').update(m[1]).digest('base64') + "'",
          )
          const policy = [
            "default-src 'none'",
            "base-uri 'none'",
            "form-action 'none'",
            'script-src ' + hashes.join(' '),
            "style-src 'unsafe-inline'",
            'img-src data: blob:',
            'font-src data:',
            "connect-src 'none'",
            "frame-src 'none'",
          ].join('; ')
          const license = readFileSync(new URL('./src/components/arc/LICENSE', import.meta.url), 'utf8')
          asset.source =
            html.replace(
              '<head>',
              '<head><meta http-equiv="Content-Security-Policy" content="' + policy + '">',
            ) +
            '\n<!-- Arc UI\n' +
            license +
            '-->\n'
        },
      },
    },
  ],
  build: {
    target: ['safari15', 'chrome100'],
    cssMinify: 'lightningcss',
    cssTarget: 'safari15',
    modulePreload: false,
    outDir: '../assets/arc',
    emptyOutDir: false,
  },
})
