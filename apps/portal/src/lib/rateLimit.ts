/**
 * Fixed-window limiter keyed by bucket + IP. Each endpoint passes its own bucket so a kid
 * device polling for its pairing status can't exhaust the limit the parent needs to pair it
 * from the same home network.
 */
const ipAttempts = new Map<string, { count: number; resetAt: number }>();

export function getClientIp(request: Request): string {
  return (
    request.headers.get('CF-Connecting-IP') ||
    request.headers.get('x-real-ip') ||
    request.headers.get('x-forwarded-for')?.split(',')[0].trim() ||
    'anonymous_client'
  );
}

export function checkRateLimit(
  request: Request,
  maxRequests: number = 10,
  windowMs: number = 60000,
  bucket: string = 'default'
): { allowed: boolean; remaining: number } {
  const bucketKey = `${bucket}:${getClientIp(request)}`;
  const now = Date.now();

  // Periodic garbage collection for memory hygiene
  if (ipAttempts.size > 2000) {
    for (const [key, record] of ipAttempts.entries()) {
      if (record.resetAt < now) {
        ipAttempts.delete(key);
      }
    }
  }

  const record = ipAttempts.get(bucketKey);
  if (!record || record.resetAt <= now) {
    ipAttempts.set(bucketKey, { count: 1, resetAt: now + windowMs });
    return { allowed: true, remaining: maxRequests - 1 };
  }

  if (record.count >= maxRequests) {
    return { allowed: false, remaining: 0 };
  }

  record.count += 1;
  return { allowed: true, remaining: maxRequests - record.count };
}

export function createRateLimitResponse(message = 'Too many requests. Please try again later.'): Response {
  return new Response(
    JSON.stringify({ error: message }),
    {
      status: 429,
      headers: {
        'Content-Type': 'application/json',
        'Retry-After': '60',
      },
    }
  );
}
