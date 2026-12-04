import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// Le guide des Semos (app/controllers/api/v1/my_semos_guide_controller.rb),
// comme l'écran My Semisto `semos_guide#index` et `#show` : le sommaire, la
// recherche, puis un chapitre par page. Le texte et ses valeurs viennent du
// serveur (la règle en vigueur) ; l'écran ne fait que les montrer.

export type GuideChapterLink = { key: string; number: number; title: string; summary: string };

export type SemosGuideIndex = { query: string | null; chapters: GuideChapterLink[]; results: GuideChapterLink[] | null };

export type GuideOutlet = { id: number; title: string; pole: string; price_cents: number; limits: string };
export type GuideJournalEntry = { date: string; date_text: string; lines: string[]; upcoming: boolean };

export type SemosGuideChapter = GuideChapterLink & {
  paragraphs: { text: string; soon: boolean }[];
  personal: string[];
  invite_to_activate: boolean;
  charter: { title: string; articles: { number: number; title: string; body: string }[] } | null;
  outlets: GuideOutlet[] | null;
  journal: GuideJournalEntry[] | null;
  questions: { question: string; answer: string }[] | null;
  previous: GuideChapterLink | null;
  next: GuideChapterLink | null;
};

export function useSemosGuide(q: string) {
  const query = q ? `?q=${encodeURIComponent(q)}` : "";
  return useQuery<SemosGuideIndex>({
    queryKey: ["my-semos", "guide", q],
    queryFn: ({ signal }) => api<{ my_semos_guide: SemosGuideIndex }>(`/my/semos/guide${query}`, { signal }).then((r) => r.my_semos_guide),
    placeholderData: (previous) => previous,
  });
}

export function useSemosGuideChapter(key: string) {
  return useQuery<SemosGuideChapter>({
    queryKey: ["my-semos", "guide", "chapter", key],
    queryFn: ({ signal }) =>
      api<{ my_semos_guide_chapter: SemosGuideChapter }>(`/my/semos/guide/${encodeURIComponent(key)}`, { signal }).then((r) => r.my_semos_guide_chapter),
  });
}
