import { createBrowserClient } from "@supabase/ssr";

let supabaseBrowserClient:
  | ReturnType<typeof createBrowserClient>
  | undefined;

export function createClient() {
  if (supabaseBrowserClient) {
    return supabaseBrowserClient;
  }

  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;

  if (!url || !key) {
    throw new Error(
      "Missing Supabase environment variables. Check your .env.local file."
    );
  }

  supabaseBrowserClient = createBrowserClient(url, key);

  return supabaseBrowserClient;
}