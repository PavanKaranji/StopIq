// Preserve local CSS imports; remove complete remote url(...) imports, including
// semicolons inside quoted font URLs. CSP is the independent browser boundary.
function offlineCss(code) {
  return code.replace(
    /@import\s+url\(\s*(?:"https?:[^"]*"|'https?:[^']*'|https?:[^)]*)\s*\)\s*;/g,
    "",
  );
}
module.exports = { offlineCss };
