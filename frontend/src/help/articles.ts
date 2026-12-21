// Contextual help: one article per screen (or family of screens). Articles live
// in ./articles, one file per section; their order here matters, the first
// article whose path matches wins, so a precise path comes before a broader one.
import type { HelpArticle } from "./types";
import { GENERAL_ARTICLE } from "./articles/general";
import { FIRST_ARTICLES } from "./articles/first";
import { EVERYDAY_ARTICLES } from "./articles/everyday";
import { PROJECT_ARTICLES } from "./articles/projects";

export type { HelpArticle, HelpSection, TourStep } from "./types";
export { GENERAL_ARTICLE };

export const ARTICLES: HelpArticle[] = [...FIRST_ARTICLES, ...EVERYDAY_ARTICLES, ...PROJECT_ARTICLES];

export function findArticle(pathname: string): HelpArticle {
  const path = pathname.replace(/\/+$/, "") || "/";
  return ARTICLES.find((a) => a.matches.some((m) => m.test(path))) ?? GENERAL_ARTICLE;
}
