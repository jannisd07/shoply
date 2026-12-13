// JSON in and out for `send-push-notification`. Kept local instead of
// importing _shared/http.ts: that module pulls in the Anthropic SDK, and this
// function should not move when the `ai` function's helpers change.

/** Same values as every other function: the app calls with its JWT, no cookies. */
export const CORS_HEADERS: Readonly<Record<string, string>> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

/**
 * A request is at most 100 ids, a title, a text and a few data keys. 64 KB
 * leaves room for long texts the server cuts anyway.
 */
export const MAX_BODY_BYTES = 64 * 1024;

/** The body was missing, too large or not JSON. */
export class BodyError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "BodyError";
  }
}

export function preflightResponse(): Response {
  return new Response("ok", { headers: CORS_HEADERS });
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
