import { useState } from "react";
import { ApiError } from "../../api/client";
import { useGesteDuRecording, useGestesDuRecording } from "../../api/gestesDuRecording";
import { copierTexte } from "./GestesDeLElement";
import type { Annoncer } from "./FilDuRecording";

// Les deux gestes de la barre v1 d'un OUTIL (tableau de messages, de cartes, boîte de transferts,
// rétrospectives) : le signet du recording de l'outil, offert aussi à qui ne fait que lire le projet,
// et « Copier le lien ». Écrits sur la même route que la page d'un élément (`GestesDeLElement`).

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full bg-white px-4 text-[15px] font-bold text-encre ring-1 ring-inset ring-encre/14 hover:ring-prune/40 focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60";

export function GestesDeLOutil({ recordingId, hubId, annoncer }: { recordingId: number; hubId: number; annoncer: Annoncer }) {
  const requete = useGestesDuRecording(recordingId, hubId);
  const geste = useGesteDuRecording(recordingId);
  const [erreur, setErreur] = useState<string | null>(null);
  const marque = requete.data?.bookmarked;

  const signet = () => {
    if (geste.isPending || typeof marque !== "boolean") return;
    setErreur(null);
    const voulu = !marque;
    geste.mutate(
      { hubId, chemin: "bookmark", method: voulu ? "POST" : "DELETE" },
      {
        onSuccess: () => annoncer(voulu ? "Signet posé." : "Signet retiré."),
        onError: (e) => setErreur(e instanceof ApiError && e.code === "impersonation_refused" ? "Ce geste se fait en son nom propre, pas pendant une prise d'identité." : "Le signet n'a pas pu être enregistré."),
      },
    );
  };

  return (
    <div className="flex flex-wrap items-center gap-2">
      {typeof marque === "boolean" && (
        <button type="button" aria-pressed={marque} aria-disabled={geste.isPending || undefined} onClick={signet} className={bouton}>
          {marque ? "Retirer le signet" : "Mettre un signet"}
        </button>
      )}
      <button type="button" onClick={() => copierTexte(window.location.href, annoncer)} className={bouton}>
        Copier le lien
      </button>
      {erreur && (
        <p role="alert" className="m-0 w-full text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </div>
  );
}
