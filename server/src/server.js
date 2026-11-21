// Express app: the Stripe webhook plus a few tiny pages. The webhook route MUST get the raw body,
// so it is registered before any JSON parser.
import express from 'express';

const page = (title, text) => `<!doctype html><html><head><meta charset="utf-8"><title>${title}</title>
<meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body style="margin:0;min-height:100vh;display:grid;place-items:center;background:#09090B;color:#ECECEF;font:16px Segoe UI,system-ui,sans-serif">
<div style="max-width:520px;padding:24px;text-align:center"><h2>${title}</h2><p>${text}</p></div></body></html>`;

/**
 * @param {{stripe: import('stripe').Stripe, webhookSecret: string, handleEvent: (e:any)=>Promise<any>}} opts
 */
export function createApp({ stripe, webhookSecret, handleEvent, verify, pack, freePack, bugReport, mountSite }) {
  const app = express();
  app.disable('x-powered-by');
  app.set('trust proxy', 'loopback');

  app.post('/stripe/webhook', express.raw({ type: 'application/json', limit: '1mb' }), async (req, res) => {
    const sig = req.get('stripe-signature');
    let event;
    try {
      if (!sig || !Buffer.isBuffer(req.body)) throw new Error('missing signature or body');
      event = stripe.webhooks.constructEvent(req.body, sig, webhookSecret);
    } catch (err) {
      console.warn('[webhook] rejected:', err.message);
      return res.status(400).send('Invalid signature');
    }
    try {
      const result = await handleEvent(event);
      return res.json({ received: true, ...result });
    } catch (err) {
      // 500 makes Stripe retry later (with backoff, for up to 3 days).
      console.error(`[webhook] ${event.type} ${event.id} failed:`, err);
      return res.status(500).json({ received: false });
    }
  });

  if (verify) {
    // Hardware-locked Premium check used by the app. Small JSON body only.
    app.post('/api/premium/verify', express.json({ limit: '4kb' }), (req, res, next) => {
      Promise.resolve(verify(req, res)).catch(next);
    });
  }

  if (pack) {
    // Premium pack (encrypted per request) and the undo list. Never served as a static file.
    app.post('/api/premium/pack', express.json({ limit: '8kb' }), (req, res, next) => {
      Promise.resolve(pack.pack(req, res)).catch(next);
    });
    app.post('/api/premium/undo', express.json({ limit: '8kb' }), (req, res, next) => {
      Promise.resolve(pack.undo(req, res)).catch(next);
    });
  }

  if (freePack) {
    // Free pack (free tweaks and tools, 4.3.9+): any signed-in Discord user, sealed per request.
    app.post('/api/free/pack', express.json({ limit: '8kb' }), (req, res, next) => {
      Promise.resolve(freePack(req, res)).catch(next);
    });
  }

  if (bugReport) {
    // Automatic bug reports from the app (src/bugs.js): anonymous, rate limited, redacted, deduplicated.
    app.post('/api/bug-report', express.json({ limit: '32kb' }), (req, res, next) => {
      Promise.resolve(bugReport(req, res)).catch(next);
    });
  }

  // The website (rgf21.com + www) - only handles requests for the site host.
  if (mountSite) mountSite(app);

  app.get('/health', (_req, res) => res.json({ ok: true }));
  app.get('/premium/success', (_req, res) => res.send(page('Thanks - payment received',
    'Your Premium time is added to your Discord account within a few seconds. Go back to RGF21, open <b>Premium</b> and press <b>Re-check</b>. Use <code>/status</code> in Discord to see your expiry date.')));
  app.get('/premium/cancel', (_req, res) => res.send(page('Payment cancelled', 'Nothing was charged. You can run <code>/premium</code> in Discord again any time.')));
  app.get('/premium/portal-return', (_req, res) => res.send(page('All set', 'You can close this tab and go back to Discord.')));
  // Bad JSON (or any error) on the API: a short JSON answer, never a stack trace.
  app.use((err, req, res, _next) => {
    if (err?.type === 'entity.parse.failed' || err?.type === 'entity.too.large') return res.status(400).json({ error: 'bad_request' });
    console.error('[http] error:', err);
    return res.status(500).json({ error: 'server_error' });
  });
  return app;
}
