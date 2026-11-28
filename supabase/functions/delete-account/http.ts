// JSON in and out for `delete-account`. A local copy of the two helpers from
// _shared/http.ts: that module imports _shared/claude.ts and with it the
// Anthropic SDK, which this function has no use for.

import { CORS_HEADERS } from "../_shared/cors.ts";

/** A deletion request is three short strings; 64 KB is far more than enough. */
export const MAX_BODY_BYTES = 64 * 1024;

/** The body was missing, too large or not JSON (the handler answers 400). */
export class BodyError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "BodyError";
  }
}

export function jsonResponse(body: unknown, status = 200, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json", ...headers },
  });
}

/** Reads at most `maxBytes` and parses JSON; throws BodyError otherwise. */
export async function readJsonBody(req: Request, maxBytes = MAX_BODY_BYTES): Promise<unknown> {
  const declared = Number(req.headers.get("content-length") ?? "");
  if (Number.isFinite(declared) && declared > maxBytes) throw new BodyError("body too large");
  if (!req.body) throw new BodyError("empty body");

  const reader = req.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > maxBytes) {
      await reader.cancel();
      throw new BodyError("body too large");
    }
    chunks.push(value);
  }

  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  try {
    return JSON.parse(new TextDecoder().decode(bytes));
  } catch {
    throw new BodyError("body is not JSON");
  }
}
