import { useEffect, useState } from "react";

// Reads the design tokens as the browser applies them right now: the custom
// properties that Tailwind writes on :root from styles/app.css. Nothing is
// copied here, so a token changed in app.css shows its new value on the design
// system page, exactly as every screen gets it.

export type TokenFamily = "color" | "radius" | "spacing" | "shadow" | "text" | "container" | "font";

const PREFIXES: Record<TokenFamily, string> = {
  color: "--color-",
  radius: "--radius-",
  spacing: "--spacing-",
  shadow: "--shadow-",
  text: "--text-",
  container: "--container-",
  font: "--font-",
};

// Tailwind 4 nests the theme in `@layer theme { :root, :host { … } }`: walk the
// grouping rules down to the style rules that target :root.
function collectRootNames(rules: CSSRuleList, names: Set<string>) {
  for (const rule of Array.from(rules)) {
    if (rule instanceof CSSStyleRule) {
      if (!/(^|,)\s*:root\b/.test(rule.selectorText)) continue;
      for (const prop of Array.from(rule.style)) if (prop.startsWith("--")) names.add(prop);
    } else if ("cssRules" in rule && (rule as CSSGroupingRule).cssRules) {
      collectRootNames((rule as CSSGroupingRule).cssRules, names);
    }
  }
}

export function rootTokenNames(): string[] {
  const names = new Set<string>();
  for (const sheet of Array.from(document.styleSheets)) {
    try {
      collectRootNames(sheet.cssRules, names);
    } catch {
      // A cross-origin sheet (none today) cannot be read; it has no tokens of ours.
    }
  }
  return [...names];
}

export function tokenValue(name: string): string {
  return getComputedStyle(document.documentElement).getPropertyValue(name).trim();
}

export type LiveTokens = {
  // Value of `--<family>-<name>`, "" when the token is not defined.
  value: (family: TokenFamily, name: string) => string;
  // Every name of a family defined in the stylesheets (without its prefix).
  names: (family: TokenFamily) => string[];
};

export function useLiveTokens(): LiveTokens {
  const [all, setAll] = useState<string[]>([]);
  const [version, setVersion] = useState(0);
  useEffect(() => {
    setAll(rootTokenNames());
    // Vite replaces app.css in place when it changes in dev: read it again.
    const observer = new MutationObserver(() => {
      setAll(rootTokenNames());
      setVersion((v) => v + 1);
    });
    observer.observe(document.head, { childList: true, subtree: true, characterData: true });
    return () => observer.disconnect();
  }, []);
  void version;
  return {
    value: (family, name) => tokenValue(`${PREFIXES[family]}${name}`),
    names: (family) =>
      all
        .filter((n) => n.startsWith(PREFIXES[family]))
        .map((n) => n.slice(PREFIXES[family].length))
        .sort((a, b) => a.localeCompare(b, "fr")),
  };
}
