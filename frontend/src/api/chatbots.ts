import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les chatbots d'un chat (GET/POST /recordings/:id/chatbots, PATCH/DELETE
// …/chatbots/:id, POST …/chatbots/:id/regenerate ; #49). À l'écran (session),
// la liste porte aussi l'URL de webhook de chaque bot et le chat avec son
// projet, comme la v1 les montrait à quiconque gère les bots du chat.
export type Chatbot = {
  id: number;
  name: string;
  service: string;
  active: boolean;
  created_at: string;
  token?: string;
  webhook_url?: string;
};

export type ChatChatbots = {
  chatbots: Chatbot[];
  campfire?: { id: number; title: string; href: string; project: { id: number; name: string; href: string } };
};

const key = (id: string | undefined) => ["chatbots", id] as const;
const path = (id: string | undefined) => `/recordings/${encodeURIComponent(id ?? "")}/chatbots`;

export function useChatbots(id: string | undefined) {
  return useQuery<ChatChatbots>({ queryKey: key(id), enabled: !!id, queryFn: ({ signal }) => api<ChatChatbots>(path(id), { signal }) });
}

// Chaque geste relit la liste : l'écran montre toujours ce que le serveur garde.
function useAction<V>(id: string | undefined, perform: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({ mutationFn: perform, onSuccess: () => client.invalidateQueries({ queryKey: key(id), exact: true }) });
}

export const useAddChatbot = (id: string | undefined) =>
  useAction(id, (v: { name: string; service: string }) => api<{ chatbot: Chatbot }>(path(id), { method: "POST", body: v }));

export const useEditChatbot = (id: string | undefined) =>
  useAction(id, ({ bot, ...v }: { bot: number; name?: string; active?: boolean }) =>
    api<{ chatbot: Chatbot }>(`${path(id)}/${bot}`, { method: "PATCH", body: v }),
  );

export const useRegenerateChatbot = (id: string | undefined) =>
  useAction(id, (bot: number) => api<{ chatbot: Chatbot }>(`${path(id)}/${bot}/regenerate`, { method: "POST" }));

export const useDeleteChatbot = (id: string | undefined) => useAction(id, (bot: number) => api<void>(`${path(id)}/${bot}`, { method: "DELETE" }));
