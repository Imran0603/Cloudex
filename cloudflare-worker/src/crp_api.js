// CRP API Router (Section 11)
// All `/api/crp/*` routes enforce caller authentication before forwarding into `CrpCoordinatorDO`.

export async function handleCrpApiRequest({
  request,
  url,
  env,
  caller,
  jsonResponse,
  corsHeaders,
}) {
  if (!url.pathname.startsWith('/api/crp/') && !url.pathname.startsWith('/api/ai/vision')) {
    return null;
  }

  if (!caller || !caller.authenticated || !caller.cloudexId) {
    return jsonResponse(
      { ok: false, error: 'Authentication required for CloudeX Resource Pool & Vision API' },
      401
    );
  }

  if (!env.CRP_HUB) {
    return jsonResponse(
      { ok: false, error: 'CRP_HUB Durable Object binding is not configured in wrangler.toml' },
      503
    );
  }

  const doPath = url.pathname.startsWith('/api/ai/vision')
    ? url.pathname.replace(/^\/api\/ai/, '')
    : (url.pathname.replace(/^\/api\/crp/, '') || '/');
  const forwardUrl = new URL(`https://crp-hub.internal${doPath}${url.search}`);

  const forwardHeaders = new Headers(request.headers);
  forwardHeaders.set('X-CRP-Actor', caller.cloudexId);
  if (caller.email) forwardHeaders.set('X-CRP-Actor-Email', caller.email);

  const stub = env.CRP_HUB.get(env.CRP_HUB.idFromName('cloudex-crp-coordinator-v1'));
  const hasBody = request.method !== 'GET' && request.method !== 'HEAD';
  const doRes = await stub.fetch(
    new Request(forwardUrl.toString(), {
      method: request.method,
      headers: forwardHeaders,
      body: hasBody ? await request.arrayBuffer() : undefined,
    })
  );

  const outHeaders = new Headers(doRes.headers);
  Object.entries(corsHeaders).forEach(([k, v]) => outHeaders.set(k, v));
  return new Response(doRes.body, {
    status: doRes.status,
    headers: outHeaders,
  });
}
