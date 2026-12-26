import type { D1Database } from '@cloudflare/workers-types';

export const DEFAULT_PIN = '1234';

// Kept modest to stay inside the Worker CPU budget; the count is stored with each hash so it can be raised later.
const ITERATIONS = 25_000;

const toHex = (bytes: Uint8Array) => Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
const fromHex = (hex: string) => new Uint8Array((hex.match(/../g) ?? []).map((h) => parseInt(h, 16)));

async function derive(pin: string, salt: Uint8Array, iterations: number): Promise<Uint8Array> {
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(pin), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits(
    { name: 'PBKDF2', hash: 'SHA-256', salt: salt as BufferSource, iterations },
    key,
    256
  );
  return new Uint8Array(bits);
}

export async function hashPin(pin: string): Promise<string> {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  return `pbkdf2$${ITERATIONS}$${toHex(salt)}$${toHex(await derive(pin, salt, ITERATIONS))}`;
}

export async function verifyPinHash(pin: string, stored: string): Promise<boolean> {
  const [scheme, iterations, salt, hash] = stored.split('$');
  if (scheme !== 'pbkdf2' || !hash) return false;
  const expected = fromHex(hash);
  const actual = await derive(pin, fromHex(salt), Number(iterations));
  if (expected.length !== actual.length) return false;
  let diff = 0;
  for (let i = 0; i < actual.length; i++) diff |= actual[i] ^ expected[i];
  return diff === 0;
}

/** The PIN still stored as plain text, or null once it has been hashed. */
async function readLegacyPin(db: D1Database, familyId: string): Promise<{ hash: string | null; legacy: string | null }> {
  const family = await db
    .prepare('SELECT pin_hash, parent_pin FROM families WHERE id = ?')
    .bind(familyId)
    .first<{ pin_hash: string | null; parent_pin: string | null }>();
  if (family?.pin_hash) return { hash: family.pin_hash, legacy: null };
  // The Studio login has always read admin_settings, so that value wins for the owner's workspace
  const admin =
    familyId === 'default_family'
      ? await db.prepare("SELECT value FROM admin_settings WHERE key = 'parent_pin'").first<{ value: string | null }>()
      : null;
  return { hash: null, legacy: admin?.value || family?.parent_pin || DEFAULT_PIN };
}

export async function hasCustomPin(db: D1Database, familyId: string): Promise<boolean> {
  const { hash, legacy } = await readLegacyPin(db, familyId);
  return Boolean(hash) || legacy !== DEFAULT_PIN;
}

export async function setFamilyPin(db: D1Database, familyId: string, pin: string): Promise<void> {
  const statements = [
    db.prepare('UPDATE families SET pin_hash = ?, parent_pin = NULL WHERE id = ?').bind(await hashPin(pin), familyId),
  ];
  if (familyId === 'default_family') {
    statements.push(db.prepare("DELETE FROM admin_settings WHERE key = 'parent_pin'"));
  }
  await db.batch(statements);
}

/** Checks a PIN and replaces a matching plain-text one with its hash. */
export async function verifyFamilyPin(
  db: D1Database,
  familyId: string,
  pin: string
): Promise<{ ok: boolean; mustChange: boolean }> {
  const { hash, legacy } = await readLegacyPin(db, familyId);
  if (hash) return { ok: await verifyPinHash(pin, hash), mustChange: false };
  if (pin !== legacy) return { ok: false, mustChange: false };
  // The well-known default is never saved as if it were a chosen PIN
  if (pin === DEFAULT_PIN) return { ok: true, mustChange: true };
  await setFamilyPin(db, familyId, pin);
  return { ok: true, mustChange: false };
}
