const path = require("node:path");

function isSecretLikeName(file) {
  const name = path.posix.basename(String(file)).toLowerCase();
  return (
    name.startsWith(".env") ||
    /\.(p8|pem|jks|keystore)$/.test(name) ||
    name.startsWith("serviceaccount") ||
    name.includes("adminsdk")
  );
}

function canonicalRemote(raw) {
  if (!raw) return "";
  let value = String(raw).trim().replace(/^([^@]+)@([^:]+):/, "ssh://$1@$2/");
  try {
    const parsed = new URL(value);
    if (parsed.username !== "git") parsed.username = "";
    parsed.password = "";
    parsed.search = "";
    parsed.hash = "";
    parsed.pathname = parsed.pathname.replace(/\/+$/, "").replace(/\.git$/i, "");
    return parsed.toString().replace(/\/$/, "").toLowerCase();
  } catch {
    return value.replace(/[?#].*$/, "").replace(/\/+$/, "").replace(/\.git$/i, "").toLowerCase();
  }
}

function hasBackupRepositoryName(raw) {
  const canonical = canonicalRemote(raw);
  const repoName = canonical.split(/[/:]/).filter(Boolean).at(-1) ?? "";
  return repoName.includes("backup");
}

function selectPushTargets(repo, remoteUrls, { allowVidyaOrigin = false, vidyaBackupNonDeploying = false } = {}) {
  const targets = [];
  if (remoteUrls.backup) {
    if (repo === "vidyanexus" && !vidyaBackupNonDeploying) {
      throw new Error("VidyaNexus backup push requires local remote.backup.stopiq-nondeploying=true attestation");
    }
    if (
      remoteUrls.origin &&
      canonicalRemote(remoteUrls.backup) === canonicalRemote(remoteUrls.origin)
    ) {
      throw new Error("backup remote aliases origin; refusing backup push");
    }
    if (!hasBackupRepositoryName(remoteUrls.backup)) {
      throw new Error("backup remote URL must identify a dedicated backup repository");
    }
    targets.push("backup");
  }
  if (repo === "vidyanexus" && allowVidyaOrigin && remoteUrls.origin) {
    targets.push("origin");
  }
  return targets;
}

module.exports = { canonicalRemote, hasBackupRepositoryName, isSecretLikeName, selectPushTargets };
