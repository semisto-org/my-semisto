import { useEffect, useId, useRef, useState, type KeyboardEvent } from "react";
import { useKeepInViewport } from "../../ui/useKeepInViewport";
import { ApiError } from "../../api/client";
import { useGesteDuRecording, useGestesDuRecording } from "../../api/gestesDuRecording";
import { copierTexte } from "./GestesDeLElement";
import type { Annoncer } from "./FilDuRecording";

// Tool-bar gestures from v1 (message board, card board, inbox, retrospectives):
// bookmark (also for readers) and « Copier le lien ». Both live behind a ··· menu
// at the top right of the header, same API routes as GestesDeLElement.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const item = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`;

export function GestesDeLOutil({ recordingId, hubId, annoncer }: { recordingId: number; hubId: number; annoncer: Annoncer }) {
  const requete = useGestesDuRecording(recordingId, hubId);
  const geste = useGesteDuRecording(recordingId);
  const [erreur, setErreur] = useState<string | null>(null);
  const [ouvert, setOuvert] = useState(false);
  const marque = requete.data?.bookmarked;
  const declencheur = useRef<HTMLButtonElement>(null);
  const liste = useRef<HTMLDivElement>(null);
  useKeepInViewport(liste, ouvert);
  const idMenu = useId();

  useEffect(() => {
    if (!ouvert) return;
    const dehors = (e: MouseEvent) => {
      const cible = e.target as Node;
      if (!liste.current?.contains(cible) && !declencheur.current?.contains(cible)) setOuvert(false);
    };
    document.addEventListener("mousedown", dehors);
    return () => document.removeEventListener("mousedown", dehors);
  }, [ouvert]);

  useEffect(() => {
    if (!ouvert) return;
    const premier = liste.current?.querySelector<HTMLElement>('[role="menuitem"]');
    premier?.focus();
  }, [ouvert]);

  const fermer = () => {
    setOuvert(false);
    declencheur.current?.focus();
  };

  const items = () => [...(liste.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  const surTouche = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const aller = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown") aller(i + 1);
    else if (e.key === "ArrowUp") aller(i - 1);
    else if (e.key === "Home") aller(0);
    else if (e.key === "End") aller(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      fermer();
    }
  };

  const signet = () => {
    if (geste.isPending || typeof marque !== "boolean") return;
    setErreur(null);
    const voulu = !marque;
    setOuvert(false);
    declencheur.current?.focus();
    geste.mutate(
      { hubId, chemin: "bookmark", method: voulu ? "POST" : "DELETE" },
      {
        onSuccess: () => annoncer(voulu ? "Signet posé." : "Signet retiré."),
        onError: (e) => setErreur(e instanceof ApiError && e.code === "impersonation_refused" ? "Ce geste se fait en son nom propre, pas pendant une prise d'identité." : "Le signet n'a pas pu être enregistré."),
      },
    );
  };

  const copier = () => {
    setOuvert(false);
    declencheur.current?.focus();
    copierTexte(window.location.href, annoncer);
  };

  return (
    <div className="flex flex-col items-end gap-2">
      <div className="relative">
        <button
          ref={declencheur}
          type="button"
          aria-haspopup="menu"
          aria-expanded={ouvert}
          aria-controls={ouvert ? idMenu : undefined}
          aria-label="Plus d'actions"
          title="Plus d'actions"
          onClick={() => setOuvert((o) => !o)}
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste ${focus}`}
        >
          <span aria-hidden="true">···</span>
        </button>
        {ouvert && (
          <div
            ref={liste}
            id={idMenu}
            role="menu"
            aria-label="Plus d'actions"
            onKeyDown={surTouche}
            className="absolute right-0 top-full z-20 mt-1 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg"
          >
            {typeof marque === "boolean" && (
              <button type="button" role="menuitem" aria-pressed={marque} aria-disabled={geste.isPending || undefined} onClick={signet} className={item}>
                {marque ? "Retirer le signet" : "Mettre un signet"}
              </button>
            )}
            <button type="button" role="menuitem" onClick={copier} className={item}>
              Copier le lien
            </button>
          </div>
        )}
      </div>
      {erreur && (
        <p role="alert" className="m-0 w-full text-right text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}
