import { buildPdvManifest, injectPdvHead, isPdvRoute, PDV_MANIFEST_PATH } from './src/lib/pwa/pdvManifest';
import { startDispatchRetention, startDriverOfferExpiry } from './server/dispatch/retention';
import { injectDriverHead, isDriverRoute } from './src/lib/pwa/driverManifest';
import { injectWaiterHead, isWaiterRoute } from './src/lib/pwa/waiterManifest';
/**
 * Servidor do app (convenção full-stack do Google AI Studio: Express em server.ts,
 * `npm run dev` => tsx server.ts; build => dist/server.cjs; `npm start` => node dist/server.cjs).
 * Escuta process.env.PORT (Cloud Run) em 0.0.0.0.
 * Serve o SPA (dist) com fallback para index.html e as rotas PWA por loja.
 */
import 'dotenv/config';
import express from 'express';
import { isRuntimeArtifactPath } from './server/payments/privacy';
import { startPaymentRetention } from './server/payments/retention';
import { createPaymentsRouter } from './server/payments/routes';
import { createReceiptsRouter } from './server/receipts/routes';
import path from 'node:path';
import { createPwaRouter, staticAssetCacheControl } from './server/pwa/routes';
import { precompressedStatic, sendCompressedHtml } from './server/http/compression';
import { resolveSplashTestSlugs } from './server/pwa/splashTest';
import { resolveIdentityTestSlugs } from './server/pwa/identityTest';
import { splitStoreSegment } from './src/lib/pwa/appIdentity';
import fs from 'node:fs/promises';
import { injectStoreHead, storeHeadOptionsForUrl, storeSlugFromPath, withTimeout } from './server/pwa/storeHtml';
import { injectTotemHead, isTotemRoute, totemSlugFromPath } from './src/lib/pwa/totemManifest';
import { demoResolver, StoreResolver, supabaseEnvFrom, supabaseResolver } from './server/pwa/storeSource';

const isProd = process.env.NODE_ENV === 'production';

function pickResolver(): { resolver: StoreResolver; mode: string } {
  const sb = supabaseEnvFrom(process.env);
  if (sb) return { resolver: supabaseResolver(sb), mode: 'supabase (get_public_store, chave publicável)' };
  if (!isProd || process.env.PWA_DEMO_STORES === 'true') return { resolver: demoResolver(), mode: 'lojas demonstrativas locais' };
  return { resolver: async () => ({ status: 'error', message: 'Supabase não configurado' }), mode: 'sem fonte de lojas (503)' };
}

async function start() {
  const app = express();
  app.disable('x-powered-by');
  app.use('/api/payments', createPaymentsRouter());
  app.use('/api/receipts', createReceiptsRouter());
  const port = Number(process.env.PORT) || 3000;
  const distDir = path.resolve(process.cwd(), 'dist');
  const { resolver, mode } = pickResolver();

  const pwa = createPwaRouter({ resolveStore: resolver, publicDir: isProd ? distDir : path.resolve(process.cwd(), 'public'), splashTestSlugs: resolveSplashTestSlugs(process.env), identityTestSlugs: resolveIdentityTestSlugs(process.env) });
  app.use(pwa);
  app.get(PDV_MANIFEST_PATH, async (req, res, next) => {
    try {
      const slug = req.query.loja;
      const store = typeof slug === 'string' && /^[a-z0-9_-]{1,100}$/i.test(slug)
        ? await withTimeout(pwa.lookupStore(slug), 1500, null) : null;
      res.set('Cache-Control', 'no-cache').type('application/manifest+json').send(buildPdvManifest(store));
    } catch (error) { next(error); }
  });
  app.use((req, res, next) => {
    if (req.path === '/sw.js') {
      res.setHeader('Cache-Control', 'no-cache');
      res.setHeader('Service-Worker-Allowed', '/');
    } else if (req.path === '/manifest.json' || req.path.endsWith('.webmanifest')) {
      res.setHeader('Cache-Control', 'no-cache');
    }
    next();
  });

  /** HTML das vitrines (/app/<slug>...) já sai com o manifesto da loja no <head> (nunca o global). */
  async function storeHtml(req: express.Request, rawHtml: string, slug: string): Promise<string> {
    // Última leitura da loja na hora (atualiza em segundo plano); sem cache, espera no máximo 1,5 s como antes.
    // EXPERIMENTO de identidade: /app/<slug>~<versão>/ (só lojas de teste; nas demais o roteador já redirecionou).
    const seg = splitStoreSegment(slug);
    const store = await withTimeout(pwa.lookupStoreForHtml(seg.slug), 1500, null);
    return injectStoreHead(rawHtml, seg.slug, store, { ...storeHeadOptionsForUrl(req.originalUrl), ...pwa.identityHeadOptions(store, seg.identity) });
  }
  const isHtmlNav = (req: express.Request) => req.method === 'GET' && !path.extname(req.path);

  if (!isProd) {
    const { createServer } = await import('vite');
    const vite = await createServer({
      server: { middlewareMode: true, hmr: process.env.DISABLE_HMR !== 'true' },
      appType: 'spa',
    });
    app.get(['/entregador', '/entregador/*', '/convite-entregador'], async (req, res, next) => {
      if (!isHtmlNav(req)) return next();
      try {
        const raw = await vite.transformIndexHtml(req.originalUrl, await fs.readFile(path.resolve(process.cwd(), 'index.html'), 'utf8'));
        res.setHeader('Cache-Control', 'no-cache');
        res.type('html').send(injectDriverHead(raw));
      } catch (e) { next(e); }
    });
    app.get('/pdv', async (req, res, next) => {
      if (!isHtmlNav(req)) return next();
      try {
        const raw = await vite.transformIndexHtml(req.originalUrl, await fs.readFile(path.resolve(process.cwd(), 'index.html'), 'utf8'));
        res.setHeader('Cache-Control', 'no-cache');
        res.type('html').send(injectPdvHead(raw));
      } catch (e) { next(e); }
    });
    app.get(['/garcom', '/garcom/*'], async (req, res, next) => {
      if (!isHtmlNav(req)) return next();
      try {
        const raw = await vite.transformIndexHtml(req.originalUrl, await fs.readFile(path.resolve(process.cwd(), 'index.html'), 'utf8'));
        res.setHeader('Cache-Control', 'no-cache');
        res.type('html').send(injectWaiterHead(raw));
      } catch (e) { next(e); }
    });
    app.get('/app/*', async (req, res, next) => {
      const slug = storeSlugFromPath(req.path);
      if (!slug || !isHtmlNav(req)) return next();
      try {
        const raw = await vite.transformIndexHtml(req.originalUrl, await fs.readFile(path.resolve(process.cwd(), 'index.html'), 'utf8'));
        res.setHeader('Cache-Control', 'no-cache');
        res.type('html').send(await storeHtml(req, raw, slug));
      } catch (e) { next(e); }
    });
    app.get(['/totem', '/totem/*'], async (req, res, next) => {
      const slug = totemSlugFromPath(req.path);
      if (!slug || !isHtmlNav(req)) return next();
      try {
        const raw = await vite.transformIndexHtml(req.originalUrl, await fs.readFile(path.resolve(process.cwd(), 'index.html'), 'utf8'));
        const store = await withTimeout(pwa.lookupStore(slug), 1500, null);
        const title = store ? `${store.theme?.storeName || store.name} — Totem` : 'Totem do salão';
        res.setHeader('Cache-Control', 'no-cache');
        res.type('html').send(injectTotemHead(raw, slug, title, store));
      } catch (e) { next(e); }
    });
    app.use(vite.middlewares);
  } else {
    let indexHtml: Promise<string> | undefined;
    // Nunca servir o bundle do servidor como arquivo estático.
    app.use((req, res, next) => (isRuntimeArtifactPath(req.path) ? res.status(404).end() : next()));
    // Texto do build (js/css/svg/json) em brotli/gzip; imagens e o resto seguem no express.static.
    const compressed = precompressedStatic(distDir, { cacheControl: staticAssetCacheControl, defaultCacheControl: 'public, max-age=3600' });
    app.use(compressed);
    void compressed.warmup('assets');
    app.use(express.static(distDir, { index: false, maxAge: '1h', setHeaders: (res, file) => {
      const cc = staticAssetCacheControl(file);
      if (cc) res.setHeader('Cache-Control', cc);
    } }));
    app.get('*', (req, res, next) => {
      if (req.method !== 'GET' || path.extname(req.path)) return next();
      res.setHeader('Cache-Control', 'no-cache');
      const slug = storeSlugFromPath(req.path);
      if (isDriverRoute(req.path)) {
        indexHtml ??= fs.readFile(path.join(distDir, 'index.html'), 'utf8');
        indexHtml.then(raw => res.set('Cache-Control', 'no-cache').type('html').send(injectDriverHead(raw)), next);
        return;
      }
      if (isPdvRoute(req.path)) {
        indexHtml ??= fs.readFile(path.join(distDir, 'index.html'), 'utf8');
        indexHtml.then(raw => res.set('Cache-Control', 'no-cache').type('html').send(injectPdvHead(raw)), next);
        return;
      }
      if (isWaiterRoute(req.path)) {
        indexHtml ??= fs.readFile(path.join(distDir, 'index.html'), 'utf8');
        indexHtml.then(raw => res.set('Cache-Control', 'no-cache').type('html').send(injectWaiterHead(raw)), next);
        return;
      }
      if (isTotemRoute(req.path)) {
        const totemSlug = totemSlugFromPath(req.path);
        indexHtml ??= fs.readFile(path.join(distDir, 'index.html'), 'utf8');
        if (!totemSlug) { res.sendFile(path.join(distDir, 'index.html'), { headers: { 'Cache-Control': 'no-cache' } }); return; }
        indexHtml.then(async (raw) => {
          const store = await withTimeout(pwa.lookupStore(totemSlug), 1500, null);
          const title = store ? `${store.theme?.storeName || store.name} — Totem` : 'Totem do salão';
          return injectTotemHead(raw, totemSlug, title, store);
        }).then((h) => res.set('Cache-Control', 'no-cache').type('html').send(h), next);
        return;
      }
      if (!slug) { res.sendFile(path.join(distDir, 'index.html'), { headers: { 'Cache-Control': 'no-cache' } }); return; }
      indexHtml ??= fs.readFile(path.join(distDir, 'index.html'), 'utf8');
      indexHtml.then((raw) => storeHtml(req, raw, slug)).then((h) => { res.set('Cache-Control', 'no-cache'); return sendCompressedHtml(req, res, h); }).catch(next);
    });
  }

  const listener = app.listen(port, '0.0.0.0', () => {
    const stopRetention = startPaymentRetention();
    const stopDispatchRetention = startDispatchRetention();
    const stopDriverOfferExpiry = startDriverOfferExpiry();
    listener.once('close', () => { stopRetention(); stopDispatchRetention(); stopDriverOfferExpiry(); });
    console.log(`[server] ouvindo em 0.0.0.0:${port} (${isProd ? 'produção' : 'desenvolvimento'}; lojas PWA: ${mode})`);
  });
}

start().catch(() => { console.error('[server] falha ao iniciar'); process.exit(1); });

