// Cloudflare Containers Adapter (Phase 5 — Guarded by Free-First Policy)
// Real Cloudflare Containers require:
//   - Workers Paid plan ($5 USD/month minimum per account; NO free tier)
//   - Durable Object backed by SQLite storage (`storage = "sqlite"`)
//   - `[[containers]]` binding in wrangler.toml + Docker image / Dockerfile

export const CLOUDFLARE_CONTAINERS_POLICY = {
  service: 'Cloudflare Containers',
  freeTierAvailable: false,
  minimumPlan: 'Workers Paid ($5 USD/month)',
  includedAllowances: {
    memory: '25 GiB-hours/month (+$0.0000025 / GiB-second)',
    cpu: '375 vCPU-minutes/month (+$0.000020 / vCPU-second)',
    disk: '200 GB-hours/month (+$0.00000007 / GB-second)',
  },
  billingIncrement: '10ms active runtime (scale-to-zero after inactivity timeout)',
  runtimeRequirements: [
    'Durable Object with SQLite storage (`storage = "sqlite"`)',
    '`[[containers]]` block in wrangler.toml / wrangler.jsonc',
    'Valid Workers Paid subscription on target Cloudflare account',
  ],
  freeFirstDefault: true,
};

/**
 * Checks Cloudflare account token & plan eligibility without exposing tokens.
 */
export async function verifyCloudflareAccountConnection({ apiToken, cfAccountId }) {
  const token = String(apiToken || '').trim();
  const accId = String(cfAccountId || '').trim();
  if (!token || !accId) {
    return { ok: false, error: 'Missing Cloudflare Account ID or API Token' };
  }

  const headers = {
    Authorization: `Bearer ${token}`,
    'Content-Type': 'application/json',
  };

  let tokenActive = false;
  try {
    const verifyRes = await fetch('https://api.cloudflare.com/client/v4/user/tokens/verify', {
      headers,
    });
    const verifyJson = await verifyRes.json().catch(() => ({}));
    tokenActive = Boolean(verifyRes.ok && verifyJson.success && verifyJson.result?.status === 'active');
    if (!tokenActive) {
      // Fallback: test account endpoint directly in case token is account-scoped
      const accTest = await fetch(`https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(accId)}`, {
        headers,
      });
      if (!accTest.ok) {
        return {
          ok: false,
          error: verifyJson.errors?.[0]?.message || `Cloudflare token rejected (${accTest.status})`,
        };
      }
      tokenActive = true;
    }
  } catch (err) {
    return { ok: false, error: `Cloudflare connectivity error: ${err?.message || err}` };
  }

  let accountName = `Cloudflare (${accId.slice(0, 6)}...)`;
  let workersPaidEnabled = false;
  let planName = 'Workers Free';
  let d1Eligible = true;
  let workersAiEligible = true;

  try {
    const accRes = await fetch(`https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(accId)}`, {
      headers,
    });
    if (accRes.ok) {
      const accJson = await accRes.json().catch(() => ({}));
      if (accJson.success && accJson.result) {
        accountName = accJson.result.name || accountName;
      }
    }

    const subRes = await fetch(
      `https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(accId)}/subscriptions`,
      { headers }
    );
    if (subRes.ok) {
      const subJson = await subRes.json().catch(() => ({}));
      const subs = Array.isArray(subJson.result) ? subJson.result : [];
      const paidSub = subs.find((s) => {
        const rateName = String(s.rate_plan?.public_name || s.rate_plan?.id || '').toLowerCase();
        return rateName.includes('workers') && rateName.includes('paid');
      });
      if (paidSub) {
        workersPaidEnabled = true;
        planName = paidSub.rate_plan?.public_name || 'Workers Paid';
      }
    }
  } catch (_) {}

  return {
    ok: tokenActive,
    cfAccountId: accId,
    accountName,
    planName,
    workersPaidEnabled,
    containersEligible: workersPaidEnabled,
    d1Eligible,
    workersAiEligible,
    checkedAt: Date.now(),
  };
}

/**
 * Guarded deployment into Cloudflare Containers.
 * Refuses deployment unless:
 *  1. Administrator explicitly approves paid infrastructure (`approvePaidDeployment === true`)
 *  2. Target account is verified on Workers Paid (`containersEligible === true`)
 *  3. Container DO binding exists on this Worker (`env.CRP_CONTAINER`)
 */
export async function deployCloudflareContainer({
  env,
  accountRecord,
  imageRef,
  instanceName,
  approvePaidDeployment,
}) {
  if (!approvePaidDeployment) {
    return {
      ok: false,
      code: 'FREE_FIRST_BLOCKED',
      requiresApproval: true,
      policy: CLOUDFLARE_CONTAINERS_POLICY,
      error:
        'Free-First Policy: Cloudflare Containers require the Workers Paid plan ($5/month+, NO free tier). Pass approvePaidDeployment=true after administrator review.',
    };
  }

  if (!accountRecord?.workers_paid_enabled && !accountRecord?.containers_eligible) {
    return {
      ok: false,
      code: 'PLAN_NOT_ELIGIBLE',
      policy: CLOUDFLARE_CONTAINERS_POLICY,
      error:
        'Bound Cloudflare account is on Workers Free plan and is not eligible for Cloudflare Containers.',
    };
  }

  if (!env?.CRP_CONTAINER) {
    return {
      ok: false,
      code: 'BINDING_NOT_CONFIGURED',
      policy: CLOUDFLARE_CONTAINERS_POLICY,
      error:
        'Cloudflare Containers DO binding (env.CRP_CONTAINER) is not enabled in wrangler.toml. See cloudflare-worker/crp_containers.wrangler.example.toml.',
    };
  }

  const doId = env.CRP_CONTAINER.idFromName(instanceName);
  const stub = env.CRP_CONTAINER.get(doId);
  const res = await stub.fetch('https://crp-container.internal/health', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ imageRef, instanceName }),
  });
  const body = await res.json().catch(() => ({ ok: res.ok }));
  return { ok: res.ok, ...body };
}
