// Which API key a function uses. Plain TypeScript with no Deno-only imports, so the API tests can load it with Node.

/**
 * Supabase lists the new keys by name, as JSON. The legacy key covers a missing list or a list without `default`.
 * The legacy keys (`anon`, `service_role`) stop working at the end of 2026.
 */
export function pickKey(list: string | undefined, legacy: string | undefined): string {
  return (list ? JSON.parse(list).default : undefined) ?? legacy!;
}
