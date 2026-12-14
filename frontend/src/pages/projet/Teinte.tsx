import { useMutation, useQueryClient } from "@tanstack/react-query";
import { useEffect, useRef, useState } from "react";
import { api } from "../../api/client";
import { meQueryKey, useMe } from "../../api/me";

// « La goutte » (#894) : la teinte de fond PERSONNELLE, posée sous les boutons d'action de l'accueil.
// Discrète, comme en v1 : pas de libellé au repos, un panneau de huit pastilles (la palette est fermée
// et sa garde est au serveur) et le retour au défaut. Le choix s'enregistre tout de suite
// (PATCH /account/background_tint) et le fond change sans recharger (`Shell`).

export function useTeinte() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (cle: string | null) => api("/account/background_tint", { method: "PATCH", body: { background_tint: cle ?? "" } }),
    onSettled: () => client.invalidateQueries({ queryKey: meQueryKey }),
  });
}

export function GoutteDeTeinte({ onAnnonce }: { onAnnonce: (texte: string) => void }) {
  const me = useMe();
  const teinte = useTeinte();
  const [ouvert, setOuvert] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const panneau = useRef<HTMLDivElement>(null);
  const palette = me.data?.teintes ?? [];

  // Échap referme et rend le focus à la goutte ; un clic ailleurs referme sans voler le focus.
  useEffect(() => {
    if (!ouvert) return;
    const clavier = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      setOuvert(false);
      declencheur.current?.focus();
    };
    const souris = (e: MouseEvent) => {
      if (!panneau.current?.contains(e.target as Node) && !declencheur.current?.contains(e.target as Node)) setOuvert(false);
    };
    document.addEventListener("keydown", clavier);
    document.addEventListener("mousedown", souris);
    return () => {
      document.removeEventListener("keydown", clavier);
      document.removeEventListener("mousedown", souris);
    };
  }, [ouvert]);

  if (palette.length === 0) return null;

  const choisir = (cle: string | null, nom: string) => {
    if (teinte.isPending) return;
    teinte.mutate(cle, {
      onSuccess: () => onAnnonce(cle ? `Teinte de fond : ${nom}.` : "Teinte de fond par défaut."),
      onError: () => onAnnonce("La teinte n'a pas pu être enregistrée. Réessaie."),
    });
  };

  return (
    <div className="relative" data-testid="tint-picker">
      <button
        ref={declencheur}
        type="button"
        aria-expanded={ouvert}
        aria-controls="panneau-teinte"
        aria-label="Teinte de fond"
        title="Teinte de fond"
        data-testid="tint-toggle"
        onClick={() => setOuvert((o) => !o)}
        className="inline-flex min-h-11 min-w-11 items-center justify-center rounded-full text-texte-discret hover:bg-white hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
      >
        <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <path d="M12 2.7s5.4 6 5.4 9.6a5.4 5.4 0 1 1-10.8 0C6.6 8.7 12 2.7 12 2.7z" />
        </svg>
      </button>
      {ouvert && (
        <div ref={panneau} id="panneau-teinte" role="group" aria-label="Teinte de fond" className="absolute left-0 top-full z-20 mt-2 w-64 rounded-xl border border-encre/10 bg-white p-3 shadow-md">
          <p className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Teinte de fond</p>
          <div className="mt-2 flex flex-wrap gap-1.5">
            {palette.map((t) => {
              const actif = me.data?.teinte === t.cle;
              return (
                <button
                  key={t.cle}
                  type="button"
                  aria-pressed={actif}
                  aria-label={t.nom}
                  title={t.nom}
                  data-testid={`tint-swatch-${t.cle}`}
                  onClick={() => choisir(t.cle, t.nom)}
                  style={{ backgroundColor: t.couleur }}
                  className={`size-11 rounded-full border focus-visible:outline-2 focus-visible:outline-prune ${actif ? "border-loam-700 ring-2 ring-loam-700 ring-offset-1" : "border-encre/10"}`}
                />
              );
            })}
          </div>
          <button
            type="button"
            data-testid="tint-reset"
            onClick={() => choisir(null, "")}
            className="mt-3 inline-flex min-h-11 w-full items-center justify-center rounded-lg border border-filet-champ px-3 text-sm text-encre-douce hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune"
          >
            Teinte par défaut
          </button>
        </div>
      )}
    </div>
  );
}
