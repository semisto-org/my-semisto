import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// « Envoyer des Semos » (app/controllers/api/v1/my_semos_transfers_controller.rb),
// comme l'écran My Semisto `semos_transfers#new` : GET pour remplir le
// formulaire, POST pour l'envoi, immédiat et définitif. Le portefeuille est
// global : aucun X-Hub-Id. Montants en centi-Semos.

export type SemosRecipient = { id: number; name: string; city: string | null; initials: string; color: string; avatar_url: string | null };

export type SemosTransferForm = {
  status: "active" | "frozen";
  balance_cents: number;
  spendable_cents: number;
  memo_max: number;
  recipients: SemosRecipient[];
};

export type SemosTransferSent = { entry_id: number; amount_cents: number; recipient_name: string; message: string };

// `idempotencyKey`: one per filled form. A retry after a lost answer reuses it,
// and the server answers with the first transfer instead of paying again.
export type SemosTransferInput = { recipientId: number; amountCents: number; memo: string; idempotencyKey: string };

// Le montant voyage tel que le serveur le relit (`Semos::Transfer.parse_amount`) :
// « 2.50 », jamais une écriture locale à milliers qu'il refuserait.
export const amountParam = (cents: number) => `${Math.floor(cents / 100)}.${String(cents % 100).padStart(2, "0")}`;

export function useSemosTransferForm() {
  return useQuery<SemosTransferForm>({
    queryKey: ["my-semos", "transfer"],
    queryFn: ({ signal }) => api<{ my_semos_transfer: SemosTransferForm }>("/my/semos/transfer", { signal }).then((r) => r.my_semos_transfer),
  });
}

export function useSendSemos() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ recipientId, amountCents, memo, idempotencyKey }: SemosTransferInput) =>
      api<{ my_semos_transfer: SemosTransferSent }>("/my/semos/transfers", {
        method: "POST",
        body: { recipient_id: recipientId, amount: amountParam(amountCents), memo, confirm: true },
        idempotencyKey,
      }).then((r) => r.my_semos_transfer),
    // Le solde et le relevé ont bougé, ou peut-être bougé (une réponse perdue).
    onSettled: () => client.invalidateQueries({ queryKey: ["my-semos"] }),
  });
}
