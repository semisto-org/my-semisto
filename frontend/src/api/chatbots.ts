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

export type ChatbotsDuChat = {
  chatbots: Chatbot[];
  campfire?: { id: number; title: string; href: string; project: { id: number; name: string; href: string } };
};

const cle = (id: string | undefined) => ["chatbots", id] as const;
const chemin = (id: string | undefined) => `/recordings/${encodeURIComponent(id ?? "")}/chatbots`;

export function useChatbots(id: string | undefined) {
  return useQuery<ChatbotsDuChat>({ queryKey: cle(id), enabled: !!id, queryFn: ({ signal }) => api<ChatbotsDuChat>(chemin(id), { signal }) });
}

// Chaque geste relit la liste : l'écran montre toujours ce que le serveur garde.
function useGeste<V>(id: string | undefined, faire: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({ mutationFn: faire, onSuccess: () => client.invalidateQueries({ queryKey: cle(id), exact: true }) });
}

export const useAjouterChatbot = (id: string | undefined) =>
  useGeste(id, (v: { name: string; service: string }) => api<{ chatbot: Chatbot }>(chemin(id), { method: "POST", body: v }));

export const useModifierChatbot = (id: string | undefined) =>
  useGeste(id, ({ bot, ...v }: { bot: number; name?: string; active?: boolean }) =>
    api<{ chatbot: Chatbot }>(`${chemin(id)}/${bot}`, { method: "PATCH", body: v }),
  );

export const useRegenererChatbot = (id: string | undefined) =>
  useGeste(id, (bot: number) => api<{ chatbot: Chatbot }>(`${chemin(id)}/${bot}/regenerate`, { method: "POST" }));

export const useSupprimerChatbot = (id: string | undefined) => useGeste(id, (bot: number) => api<void>(`${chemin(id)}/${bot}`, { method: "DELETE" }));
