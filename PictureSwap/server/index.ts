// PictureSwap server: the only way in to the private `pictureswap` bucket.
// It never sees pairing codes or photos: clients send a slow one-way fingerprint of the
// code (`room`) and photos encrypted with a key only the two Macs can derive.
//   POST ?action=create&room=R       -> registers a new room (5 per IP per hour)
//   GET  ?action=check&room=R        -> 200 if the room exists, 404 if not
//   PUT  ?room=R&who=a  body = blob  -> stores the encrypted photo
//   GET  ?room=R&who=b               -> the encrypted photo, 404 if none
//   PUT/GET ?room=R&who=list         -> Bunnbasket's shared list, one encrypted blob per room (64 KB, kept 90 days)
//   POST ?action=expire              -> deletes photos not replaced for 7 days (hourly cron)
// Requests for rooms that don't exist count as failed guesses: 20 per IP per hour.
import { createClient } from "jsr:@supabase/supabase-js@2";

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const BUCKET = "pictureswap";
const ROOM = /^[0-9a-f]{64}$/;
const MAX_BYTES = 5 * 1024 * 1024;
const HOUR_MS = 3600 * 1000;
const WEEK_MS = 7 * 24 * HOUR_MS;
const LIST_MS = 90 * 24 * HOUR_MS;
const MAX_LIST_BYTES = 64 * 1024;
const LIMITS = { create: 5, miss: 20 } as const; // per IP per hour

const text = (body: string, status: number) => new Response(body, { status });

async function sha256(s: string): Promise<string> {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Records one hit and says whether this IP is now over the hourly limit for `kind`. */
async function overLimit(ipHash: string, kind: keyof typeof LIMITS): Promise<boolean> {
  await sb.from("pictureswap_hits").insert({ ip_hash: ipHash, kind });
  const { count } = await sb.from("pictureswap_hits").select("*", { count: "exact", head: true })
    .eq("ip_hash", ipHash).eq("kind", kind).gte("at", new Date(Date.now() - HOUR_MS).toISOString());
  return (count ?? 0) > LIMITS[kind];
}

async function blockedForMisses(ipHash: string): Promise<boolean> {
  const { count } = await sb.from("pictureswap_hits").select("*", { count: "exact", head: true })
    .eq("ip_hash", ipHash).eq("kind", "miss").gte("at", new Date(Date.now() - HOUR_MS).toISOString());
  return (count ?? 0) >= LIMITS.miss;
}

async function roomExists(room: string): Promise<boolean> {
  const { data } = await sb.from("pictureswap_rooms").select("id").eq("id", room).maybeSingle();
  return data !== null;
}

async function expire(): Promise<Response> {
  const cutoff = Date.now() - WEEK_MS;
  const old: string[] = [];
  const { data: rooms, error } = await sb.storage.from(BUCKET).list("", { limit: 1000 });
  if (error) return text(error.message, 500);
  for (const room of rooms ?? []) {
    const { data: files } = await sb.storage.from(BUCKET).list(room.name, { limit: 10 });
    for (const f of files ?? []) {
      const limit = f.name === "list.bin" ? Date.now() - LIST_MS : cutoff; // lists live longer than photos
      if (f.updated_at && Date.parse(f.updated_at) < limit) old.push(`${room.name}/${f.name}`);
    }
  }
  if (old.length) await sb.storage.from(BUCKET).remove(old);
  await sb.from("pictureswap_hits").delete().lt("at", new Date(Date.now() - 24 * HOUR_MS).toISOString());
  return text(`deleted ${old.length}`, 200);
}

Deno.serve(async (req) => {
  const url = new URL(req.url);
  const action = url.searchParams.get("action");
  if (req.method === "POST" && action === "expire") return expire();

  const ip = (req.headers.get("x-forwarded-for") ?? "unknown").split(",")[0].trim();
  const ipHash = await sha256(`pictureswap:${ip}`);
  if (await blockedForMisses(ipHash)) return text("too many tries, wait an hour", 429);

  const room = url.searchParams.get("room") ?? "";
  if (!ROOM.test(room)) return text("bad room", 400);

  if (req.method === "POST" && action === "create") {
    if (await overLimit(ipHash, "create")) return text("too many new codes, wait an hour", 429);
    const { error } = await sb.from("pictureswap_rooms").insert({ id: room });
    return error ? text("code already exists", 409) : text("ok", 200);
  }

  if (!(await roomExists(room))) {
    await overLimit(ipHash, "miss");
    return text("code not found", 404);
  }
  if (req.method === "GET" && action === "check") return text("ok", 200);

  const who = url.searchParams.get("who");
  if (who !== "a" && who !== "b" && who !== "list") return text("bad who", 400);
  const path = `${room}/${who}.bin`;

  if (req.method === "PUT") {
    const body = new Uint8Array(await req.arrayBuffer());
    if (body.length > (who === "list" ? MAX_LIST_BYTES : MAX_BYTES)) return text("too big", 413);
    const { error } = await sb.storage.from(BUCKET).upload(path, body, { contentType: "application/octet-stream", upsert: true });
    return error ? text(error.message, 500) : text("ok", 200);
  }

  if (req.method === "GET") {
    const { data, error } = await sb.storage.from(BUCKET).download(path);
    if (error || !data) return text("no photo", 404);
    return new Response(data, { headers: { "Content-Type": "application/octet-stream", "Cache-Control": "no-store" } });
  }

  return text("method not allowed", 405);
});
