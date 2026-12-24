/* global $, Application, ObjC */
// Alfred script filter: searches the desktop library or a hosted server.
const app = Application.currentApplication();
app.includeStandardAdditions = true;

const LIMIT = 30;
// Release builds are sandboxed; `mise run dev` builds are not.
const LIBRARY_PATHS = [
  "Library/Containers/dev.bookmarks.bookmarks/Data/Documents/bookmarks_db.sqlite",
  "Documents/bookmarks_db.sqlite",
];

class UserError extends Error {
  constructor(title, subtitle) {
    super(title);
    this.subtitle = subtitle;
  }
}

const env = (name) => {
  const value = $.NSProcessInfo.processInfo.environment.objectForKey(name);
  return value.isNil() ? "" : ObjC.unwrap(value).trim();
};
const quote = (text) => `'${text.replace(/'/g, `'\\''`)}'`;
const shell = (command) =>
  app.doShellScript(command, { alteringLineEndings: false });

function newestLibrary() {
  const files = $.NSFileManager.defaultManager;
  const modified = (path) => {
    const info = files.attributesOfItemAtPathError(path, null);
    return info.isNil()
      ? 0
      : info.objectForKey("NSFileModificationDate").timeIntervalSince1970;
  };
  const home = ObjC.unwrap($.NSHomeDirectory());
  return LIBRARY_PATHS.map((path) => `${home}/${path}`)
    .map((path) => ({ path, time: modified(path) }))
    .filter(({ time }) => time > 0)
    .sort((a, b) => b.time - a.time)[0]?.path;
}

// NOTE: same query as `HostedLibrary.search` in lib/server/hosted_library.dart.
function searchDesktop(query) {
  const library = env("library_path") || newestLibrary();
  if (!library) {
    throw new UserError(
      "Bookmarks library not found",
      "Open the Bookmarks app once, or set the library file in the workflow",
    );
  }
  const tokens = query.replace(/[^\p{L}\p{N}_\s]/gu, " ").match(/\S+/g) ?? [];
  if (tokens.length === 0 && query.trim()) return [];
  // Tokens hold only letters, digits and `_`, so they are safe to inline.
  const match = tokens.map((token) => `"${token}"*`).join(" ");
  const sql = `
    SELECT b.id, b.title, b.url, f.name AS folder,
      (SELECT group_concat(t.name, ', ') FROM bookmark_tags bt
       JOIN tags t ON t.id = bt.tag_id WHERE bt.bookmark_id = b.id) AS tags
    FROM bookmarks b
    ${match ? "JOIN bookmarks_fts ON bookmarks_fts.rowid = b.rowid" : ""}
    LEFT JOIN folders f ON f.id = b.folder_id
    ${match ? `WHERE bookmarks_fts MATCH '${match}'` : ""}
    ORDER BY ${match ? "bm25(bookmarks_fts), " : ""}b.created_at DESC
    LIMIT ${LIMIT}`;
  try {
    const rows = shell(
      "/usr/bin/sqlite3 -init /dev/null -readonly -json " +
        `-cmd '.timeout 1000' ${quote(library)} ${quote(sql)}`,
    );
    return JSON.parse(rows || "[]");
  } catch (error) {
    throw new UserError(
      "Cannot read the Bookmarks library",
      `Check the file path and the Alfred access in Privacy & Security. ${error.message}`,
    );
  }
}

function searchServer(query) {
  const server = env("server_url").replace(/\/+$/, "");
  if (!server) {
    throw new UserError(
      "Server URL is not set",
      "Add it in the workflow configuration",
    );
  }
  let output;
  try {
    // The header goes through stdin so `ps` never shows its secret.
    output = shell(
      `printf '%s' "$request_header" | /usr/bin/curl -sS --max-time 10 -H @- ` +
        `--get --data-urlencode ${quote(`q=${query}`)} -d limit=${LIMIT} ` +
        `-w '\\n%{http_code}' ${quote(`${server}/api/bookmarks`)}`,
    );
  } catch (error) {
    throw new UserError("Cannot reach the Bookmarks server", error.message);
  }
  const split = output.lastIndexOf("\n");
  const status = output.slice(split + 1);
  try {
    if (status === "200") return JSON.parse(output.slice(0, split)).bookmarks;
  } catch {
    // An auth proxy can answer 200 with a sign-in page.
  }
  throw new UserError(
    `Unexpected answer from the Bookmarks server (HTTP ${status})`,
    "Check the server URL. Behind an auth proxy, also set the request header",
  );
}

const toItem = ({ id, title, url, folder, tags }) => ({
  uid: id,
  title,
  subtitle: [folder, tags, url].filter(Boolean).join("  ·  "),
  arg: url,
  quicklookurl: url,
  text: { copy: url, largetype: url },
  mods: { cmd: { subtitle: "Copy URL", arg: url } },
});
const message = (title, subtitle) => ({ title, subtitle, valid: false });

// osascript calls the global `run`.
globalThis.run = ([query = ""]) => {
  let items;
  try {
    const search = env("source") === "server" ? searchServer : searchDesktop;
    items = search(query).map(toItem);
    if (items.length === 0) items = [message("No bookmarks found", query)];
  } catch (error) {
    items = [message(error.message, error.subtitle ?? "")];
  }
  return JSON.stringify({ items });
};
