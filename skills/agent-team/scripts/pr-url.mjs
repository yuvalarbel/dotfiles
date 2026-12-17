// The one PR URL boundary for scripts that hand a URL's host to gh (and with it the user's token):
// an https pull request URL on a trusted host, github.com, the host of <dir>'s origin remote, or the
// GH_HOST the caller set.
import { execFileSync } from "node:child_process";

export const PR_URL =
  /^https:\/\/([A-Za-z0-9][A-Za-z0-9.-]*)\/([A-Za-z0-9][A-Za-z0-9-]{0,38})\/(?!\.{1,2}\/)([A-Za-z0-9_.-]{1,100})\/pull\/([1-9]\d{0,9})(?:[/?#]\S*)?$/;

export function trustedHosts(dir, callerHost) {
  const hosts = new Set(["github.com"]);
  if (callerHost) hosts.add(callerHost.toLowerCase());
  try {
    const origin = execFileSync("git", ["-C", dir, "remote", "get-url", "origin"], {
      encoding: "utf8",
      stdio: ["ignore", "pipe", "ignore"],
      timeout: 10_000,
    }).trim();
    const match = origin.match(/^(?!file:)(?:(?:https|ssh):\/\/(?:[^@/]+@)?([A-Za-z0-9][A-Za-z0-9.-]*)(?::\d+)?\/|(?:[^@/:]+@)?([A-Za-z0-9][A-Za-z0-9.-]*):(?!\/\/|:))/);
    const host = match?.[1] ?? match?.[2];
    if (host) hosts.add(host.toLowerCase());
  } catch {}
  return hosts;
}

export function parsePrUrl(url, hosts) {
  const match = String(url).trim().match(PR_URL);
  if (!match) return undefined;
  const [, rawHost, owner, repo, number] = match;
  const host = rawHost.toLowerCase();
  if (!hosts.has(host) || Number(number) > 2 ** 31 - 1) return undefined;
  return { url: `https://${host}/${owner}/${repo}/pull/${number}`, host, owner, repo, number: Number(number) };
}
