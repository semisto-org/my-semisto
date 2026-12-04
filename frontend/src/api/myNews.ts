import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// Une nouvelle du mois en entier (app/controllers/api/v1/my_news_controller.rb),
// comme l'écran My Semisto `nouvelles#show`. Seules les nouvelles des QG de la
// personne se lisent ; sinon 404.

export type MyNews = { id: number; title: string; published_on: string; byline: string; body_html: string };

export function useMyNews(id: number) {
  return useQuery<MyNews>({
    queryKey: ["my-news", id],
    queryFn: ({ signal }) => api<{ my_news: MyNews }>(`/my/news/${id}`, { signal }).then((r) => r.my_news),
  });
}
