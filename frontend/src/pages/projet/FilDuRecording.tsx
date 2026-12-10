import { useQueryClient, type QueryKey } from "@tanstack/react-query";
import { LecteurNoteVocale, NoteDuComposer, noteEnAttente, useNoteVocale } from "../messagerie/Pieces";
import { useEffect, useId, useRef, useState } from "react";
import { useLocation } from "react-router";
import { ApiError } from "../../api/client";
import { envoyerFichier } from "../../api/envoiDirect";
import {
  useBoosterRecording,
  useClorreCommentaires,
  useCommenterRecording,
  useRetirerBoost,
  useSuivreRecording,
  type CommentaireDuRecording,
  type FilDuRecording,
  type LecteursDuRecording,
  type ReferenceDuRecording,
} from "../../api/recordingThread";
import { CommentCard } from "../../components/CommentCard";
import { FUSEAU } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { NomDePersonne } from "../../components/NomDePersonne";

// Le fil d'une page v2 (un message, un document) : les boosts, les abonnés et
// « Suivre », le fil de commentaires et son composeur. Les gestes passent par
// la spine, dans le hub du projet ; `cles` dit quelles requêtes recharger.

// Ce qu'il faut pour un geste sur le fil d'un élément (booster, clore les commentaires).
export type CibleDuFil = {
  projet: { hub_id: number; writable: boolean };
  recordingId: number;
  cles: readonly QueryKey[];
  // « Suivre ce message », « Suivre ce document », « Suivre ce fichier », « Suivre cette liste », « Suivre cette page ».
  genre: "message" | "document" | "fichier" | "lien" | "liste" | "e-mail" | "page" | "carte" | "colonne" | "instantané" | "tâche";
};

export type Cible = FilDuRecording & CibleDuFil;

// « ce message », « cette liste ».
const ceGenre = (genre: CibleDuFil["genre"]) => `${genre === "liste" || genre === "page" || genre === "carte" || genre === "colonne" || genre === "tâche" ? "cette" : genre === "e-mail" || genre === "instantané" ? "cet" : "ce"} ${genre}`;

const bouton = "inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";

export const corpsRiche =
  "min-w-0 text-[15px] leading-relaxed text-loam-800 [overflow-wrap:anywhere] [&_a]:font-bold [&_a]:text-brand-700 [&_a]:underline [&_blockquote]:border-l-4 [&_blockquote]:border-loam-200 [&_blockquote]:pl-3 [&_h2]:text-lg [&_h2]:font-bold [&_h3]:font-bold [&_img]:h-auto [&_img]:max-w-full [&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:my-2 [&_pre]:overflow-x-auto [&_pre]:rounded-lg [&_pre]:bg-loam-50 [&_pre]:p-3 [&_ul]:list-disc [&_ul]:pl-6";

// « 19 juil. 2026 à 14:05 », à Bruxelles comme le reste de l'app.
export const dateEtHeure = (iso: string) => {
  const d = new Date(iso);
  const jour = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: FUSEAU }).format(d);
  const heure = new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: FUSEAU }).format(d);
  return `${jour} à ${heure}`;
};

const prevenus = (n: number) =>
  n === 0
    ? "Personne ne sera prévenu quand quelqu'un commentera."
    : `${n} personne${n > 1 ? "s seront prévenues" : " sera prévenue"} quand quelqu'un commentera.`;

// Un refus du serveur (projet passé en lecture seule, fil clos entre-temps) :
// la page rechargée ne propose plus le geste.
const estUnRefus = (e: unknown) => e instanceof ApiError && (e.code === "read_only_project" || e.status === 422);

const refus = (e: unknown, defaut: string) =>
  e instanceof ApiError && e.code === "read_only_project"
    ? "Tu lis ce projet sans pouvoir y écrire."
    : e instanceof ApiError && e.status === 422
      ? "Les commentaires sont clos."
      : defaut;

export type Annoncer = (t: string) => void;

// Les réactions rapides de la v1 (`Boost::QUICK`) et la longueur maximale d'un boost.
const RAPIDES = ["🙌", "👍", "👏", "👋", "❤️", "😂", "😊", "🎉", "💪", "🔥"];
const BOOST_MAX = 16;

const refusBoost = (e: unknown) =>
  e instanceof ApiError && e.code === "read_only_project"
    ? "Tu lis ce projet sans pouvoir y écrire."
    : e instanceof ApiError && e.code === "boost_not_found"
      ? "Ce boost n'est plus là : la page vient d'être relue."
      : e instanceof ApiError && e.status === 422
        ? `Un boost tient en ${BOOST_MAX} caractères au plus.`
        : "Le boost n'a pas pu être enregistré.";

// Les boosts d'un élément : les pastilles (avec le geste de retirer SON boost) et
// « Booster » (quelques emojis, ou un mot court), pour qui écrit dans le projet,
// comme la barre de boosts de la v1. Sans `cible`, les boosts se lisent seulement.
// Clore le fil d'un élément (il reste lisible, plus personne n'y ajoute) ou le
// rouvrir, pour qui écrit dans le projet, comme le menu ••• de la v1.
export function CloreLesCommentaires({ cible, clos, annoncer }: { cible: CibleDuFil; clos: boolean; annoncer: Annoncer }) {
  const clore = useClorreCommentaires(cible.recordingId, cible.cles);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const basculer = () => {
    if (clore.isPending) return;
    setErreur(null);
    const voulu = !clos;
    clore.mutate(
      { hubId: cible.projet.hub_id, clore: voulu },
      {
        onSuccess: () => annoncer(voulu ? "Commentaires clos : plus personne ne peut commenter." : "Commentaires rouverts."),
        onError: (e) => {
          setErreur(
            e instanceof ApiError && e.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire."
              : voulu
                ? "Les commentaires n'ont pas pu être clos."
                : "Les commentaires n'ont pas pu être rouverts.",
          );
          setNErreur((n) => n + 1);
        },
      },
    );
  };
  return (
    <>
      <button
        type="button"
        aria-disabled={clore.isPending || undefined}
        onClick={basculer}
        className={`${bouton} bg-white text-loam-800 ring-1 ring-inset ring-loam-300 aria-disabled:opacity-60 print:hidden`}
      >
        {clos ? "Rouvrir les commentaires" : "Clore les commentaires"}
      </button>
      {erreur && (
        <p key={nErreur} role="alert" className="m-0 basis-full text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </>
  );
}

export function Boosts({ boosts, cible, annoncer }: { boosts: FilDuRecording["boosts"]; cible?: CibleDuFil; annoncer?: Annoncer }) {
  const ecrire = Boolean(cible?.projet.writable && annoncer);
  const poser = useBoosterRecording(cible?.recordingId ?? 0, cible?.cles ?? []);
  const retirer = useRetirerBoost(cible?.recordingId ?? 0, cible?.cles ?? []);
  const ids = useId();
  const [ouvert, setOuvert] = useState(false);
  const [texte, setTexte] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const ouvrir = useRef<HTMLButtonElement>(null);
  const champ = useRef<HTMLInputElement>(null);
  const premier = useRef<HTMLButtonElement>(null);
  const occupe = poser.isPending || retirer.isPending;
  if (boosts.length === 0 && !ecrire) return null;

  const dire = (t: string) => {
    setErreur(t);
    setNErreur((n) => n + 1);
  };
  const fermer = () => {
    setOuvert(false);
    setTexte("");
    setErreur(null);
    window.setTimeout(() => ouvrir.current?.focus());
  };
  const booster = (contenu: string) => {
    if (occupe || !cible || !annoncer) return;
    const c = contenu.trim();
    if (!c) {
      dire("Écris ton boost, ou choisis un emoji.");
      champ.current?.focus();
      return;
    }
    setErreur(null);
    poser.mutate(
      { hubId: cible.projet.hub_id, content: c },
      {
        onSuccess: () => {
          annoncer(`Ton boost ${c} est posé.`);
          fermer();
        },
        onError: (e) => dire(refusBoost(e)),
      },
    );
  };
  const enlever = (id: number, contenu: string) => {
    if (occupe || !cible || !annoncer) return;
    retirer.mutate(
      { hubId: cible.projet.hub_id, boostId: id },
      {
        onSuccess: () => {
          annoncer(`Ton boost ${contenu} est retiré.`);
          // La pastille a disparu : le focus va au bouton « Booster » (ou, composeur ouvert, à son premier emoji).
          window.setTimeout(() => (ouvrir.current ?? premier.current)?.focus());
        },
        onError: (e) => dire(refusBoost(e)),
      },
    );
  };

  return (
    <div className="mt-5 flex flex-col gap-2" data-testid="boosts">
      <div className="flex flex-wrap items-center gap-2">
        {boosts.length > 0 && (
          <ul aria-label="Boosts" className="m-0 flex list-none flex-wrap gap-2 p-0">
            {boosts.map((b) => (
              <li key={b.id} className="inline-flex items-center gap-1 rounded-full bg-loam-50 px-2.5 py-1 text-sm ring-1 ring-inset ring-loam-200">
                <span>{b.content}</span>
                <span className="text-xs text-loam-700 [overflow-wrap:anywhere]">
                  <span className="sr-only">Boost de </span>
                  {b.auteur?.name ?? "Quelqu'un"}
                </span>
                {ecrire && b.mine && (
                  <button
                    type="button"
                    aria-disabled={occupe || undefined}
                    onClick={() => enlever(b.id, b.content)}
                    className="-my-1 -mr-2.5 inline-flex h-11 w-11 shrink-0 print:hidden items-center justify-center rounded-full text-loam-600 hover:text-red-700 focus-visible:outline-2 focus-visible:outline-brand-600"
                  >
                    <span aria-hidden="true">✕</span>
                    <span className="sr-only">Retirer ton boost {b.content}</span>
                  </button>
                )}
              </li>
            ))}
          </ul>
        )}
        {ecrire && !ouvert && (
          <button
            ref={ouvrir}
            type="button"
            onClick={() => {
              setOuvert(true);
              window.setTimeout(() => premier.current?.focus());
            }}
            className={`${bouton} gap-1 bg-white text-loam-800 ring-1 ring-inset ring-loam-300 print:hidden`}
          >
            <span aria-hidden="true">🚀</span>Booster
          </button>
        )}
      </div>
      {ecrire && ouvert && (
        <form
          role="group"
          aria-label={`Booster ${cible ? ceGenre(cible.genre) : "cet élément"}`}
          noValidate
          className="flex flex-col gap-2 rounded-xl bg-loam-50 px-4 py-3 print:hidden"
          onSubmit={(e) => {
            e.preventDefault();
            booster(texte);
          }}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              fermer();
            }
          }}
        >
          <div className="flex flex-wrap gap-1">
            {RAPIDES.map((emoji, i) => (
              <button
                key={emoji}
                ref={i === 0 ? premier : undefined}
                type="button"
                aria-disabled={occupe || undefined}
                onClick={() => booster(emoji)}
                className="inline-flex h-11 w-11 items-center justify-center rounded-full bg-white text-xl ring-1 ring-inset ring-loam-200 hover:bg-humus-50 focus-visible:outline-2 focus-visible:outline-brand-600"
              >
                <span aria-hidden="true">{emoji}</span>
                <span className="sr-only">Booster avec {emoji}</span>
              </button>
            ))}
          </div>
          <label htmlFor={`${ids}-texte`} className="text-sm font-bold text-loam-700">
            Ou écris un boost court
          </label>
          <div className="flex flex-wrap gap-2">
            <input
              ref={champ}
              id={`${ids}-texte`}
              value={texte}
              maxLength={BOOST_MAX}
              onChange={(e) => {
                setTexte(e.target.value);
                if (erreur) setErreur(null);
              }}
              aria-invalid={erreur ? true : undefined}
              aria-describedby={erreur ? `${ids}-aide ${ids}-erreur` : `${ids}-aide`}
              className="min-h-11 w-40 min-w-0 rounded-lg border border-loam-300 bg-white px-3 focus-visible:outline-2 focus-visible:outline-brand-600"
            />
            <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
              {poser.isPending ? "Envoi…" : "Booster"}
            </button>
            <button type="button" onClick={fermer} className={`${bouton} bg-white text-loam-700 ring-1 ring-inset ring-loam-300`}>
              Annuler
            </button>
          </div>
          <p id={`${ids}-aide`} className="m-0 text-xs text-loam-600">
            {BOOST_MAX} caractères au plus.
          </p>
        </form>
      )}
      {erreur && (
        <p key={nErreur} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </div>
  );
}

export function Abonnes({ cible, annoncer }: { cible: Cible; annoncer: Annoncer }) {
  const suivre = useSuivreRecording(cible.recordingId, cible.cles);
  const [erreur, setErreur] = useState<string | null>(null);
  const phrase = useRef<HTMLParagraphElement>(null);
  const basculer = () => {
    if (suivre.isPending) return;
    setErreur(null);
    const voulu = !cible.abonne;
    suivre.mutate(
      { hubId: cible.projet.hub_id, suivre: voulu },
      {
        onSuccess: () => annoncer(voulu ? `Tu suis ${ceGenre(cible.genre)}.` : `Tu ne suis plus ${ceGenre(cible.genre)}.`),
        onError: (e) => {
          const texte = refus(e, "Le changement n'a pas pu être enregistré.");
          setErreur(texte);
          if (!estUnRefus(e)) return; // l'alerte suffit, une seule annonce
          annoncer(texte);
          // La page rechargée n'a plus le bouton : le focus va à la phrase voisine.
          window.setTimeout(() => {
            if (!document.querySelector("[data-suivre]")) phrase.current?.focus();
          });
        },
      },
    );
  };
  return (
    <div className="mt-5 flex flex-col gap-2 border-t border-loam-900/10 pt-4">
      <div className="flex flex-wrap items-center gap-3">
        {cible.projet.writable && (
          <button
            type="button"
            data-suivre
            aria-pressed={cible.abonne}
            aria-disabled={suivre.isPending || undefined}
            onClick={basculer}
            className={`${bouton} gap-2 ${cible.abonne ? "bg-brand-600 text-white" : "bg-white text-brand-800 ring-1 ring-inset ring-brand-300"} aria-disabled:opacity-60 print:hidden`}
          >
            {cible.abonne && <span aria-hidden="true">✓</span>}
            Suivre {ceGenre(cible.genre)}
          </button>
        )}
        <p ref={phrase} tabIndex={-1} className="m-0 text-sm text-loam-700 focus:outline-none">
          {prevenus(cible.abonnes.length)}
        </p>
      </div>
      {cible.abonnes.length > 0 && (
        <details className="text-sm">
          <summary className="inline-flex min-h-11 cursor-pointer items-center text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
            Voir les abonnés
          </summary>
          <ul className="m-0 flex list-none flex-wrap gap-x-4 gap-y-1 p-0">
            {cible.abonnes.map((a, i) => (
              <li key={a.id ?? i} className="text-loam-700 [overflow-wrap:anywhere]">
                {a.name}
              </li>
            ))}
          </ul>
        </details>
      )}
      {erreur && cible.projet.writable && (
        <p role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </div>
  );
}

// Un lien direct vers un commentaire : `#comment-<id>` (React) ou
// `#comment_<id>` (liens de la v1, e-mails, notifications).
export const idDuCommentaireDuLien = (hash: string): number | null => {
  const m = /^#comment[-_](\d+)$/.exec(hash);
  return m ? Number(m[1]) : null;
};

type PropsCommentaires = {
  cible: Cible;
  annoncer: Annoncer;
  texte: string;
  setTexte: (t: string) => void;
  // Sous un e-mail transféré dont l'expéditeur est connu : le commentaire peut
  // aussi lui partir en réponse (v1 `inbox_forwards/_comment_kind_fields`).
  reponseA?: string | null;
};

// « Référencé dans » (v1 `shared/_recording_references`) : chaque endroit qui lie cet
// élément. La phrase sur la portée est dite même quand la liste est courte : sans
// elle, une liste incomplète passerait pour la liste entière.
export function References({ references }: { references: ReferenceDuRecording[] | undefined }) {
  if (!references || references.length === 0) return null;
  return (
    <section aria-labelledby="t-references" className="flex flex-col gap-2">
      <h2 id="t-references" className="m-0 text-lg font-bold text-loam-900">
        Références
      </h2>
      <ul className="m-0 flex list-none flex-col gap-1 p-0 text-[15px]">
        {references.map((r, i) => (
          <li key={`${r.id}-${i}`}>
            Mentionné dans{" "}
            <a href={ouvrirRecording(r.id)} className="inline-flex min-h-11 items-center font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
              « {r.titre} »
            </a>{" "}
            <span className="text-loam-600">
              · {r.genre} · {r.projet}
            </span>
          </li>
        ))}
      </ul>
      <p className="m-0 text-xs text-loam-600">Tu ne vois que les références venant de projets auxquels tu as accès.</p>
    </section>
  );
}

export function Commentaires({ cible, annoncer, texte, setTexte, reponseA }: PropsCommentaires) {
  const commenter = useCommenterRecording(cible.recordingId, cible.cles);
  // La note vocale du commentaire (v1 `shared/_voice_recorder`) : enregistrée,
  // envoyée tout de suite, elle part avec le texte, ou seule.
  const note = useNoteVocale(cible.projet.hub_id, annoncer, "commentaire");
  const [erreur, setErreur] = useState<string | null>(null);
  // Change à chaque refus : la même phrase deux fois de suite est redite.
  const [nErreur, setNErreur] = useState(0);
  const champ = useRef<HTMLTextAreaElement>(null);
  const [focusDernier, setFocusDernier] = useState(false);
  const liste = useRef<HTMLOListElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const clos = useRef<HTMLParagraphElement>(null);
  const ecrire = cible.projet.writable;
  const [nature, setNature] = useState<"internal" | "reply">("internal");

  // Le lien direct : une fois la liste rendue, la page défile jusqu'au
  // commentaire désigné et lui donne le focus, une seule fois par lien.
  const { hash } = useLocation();
  const dejaAtteint = useRef<string | null>(null);
  useEffect(() => {
    const id = idDuCommentaireDuLien(hash);
    if (id === null || dejaAtteint.current === hash) return;
    if (!document.getElementById(`comment-${id}`)) return;
    // Après la page : elle pose le focus sur son titre à l'arrivée, dans le
    // même rendu, et le lien direct doit avoir le dernier mot.
    const minuteur = window.setTimeout(() => {
      const carte = document.getElementById(`comment-${id}`);
      if (!carte) return;
      dejaAtteint.current = hash;
      carte.scrollIntoView?.({ block: "center" });
      carte.focus({ preventScroll: true });
    });
    return () => window.clearTimeout(minuteur);
  }, [hash, cible.commentaires]);

  // Le commentaire publié, une fois la page rechargée : le focus va sur lui.
  useEffect(() => {
    if (!focusDernier) return;
    liste.current?.querySelector<HTMLElement>("li:last-child")?.focus();
    setFocusDernier(false);
  }, [focusDernier, cible.commentaires.length]);

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (commenter.isPending) return;
    const attente = noteEnAttente(note);
    if (attente) {
      setErreur(attente);
      setNErreur((n) => n + 1);
      return;
    }
    if (!texte.trim() && !note.signedId) {
      // Le focus sur le champ fait entendre aria-invalid et la phrase liée.
      setErreur("Écris ton commentaire ou enregistre une note vocale avant de le publier.");
      setNErreur((n) => n + 1);
      champ.current?.focus();
      return;
    }
    setErreur(null);
    commenter.mutate(
      { hubId: cible.projet.hub_id, texte, noteVocale: note.signedId, ...(reponseA ? { kind: nature } : {}) },
      {
        onSuccess: () => {
          setTexte("");
          note.vider();
          annoncer(reponseA && nature === "reply" ? `Réponse envoyée à ${reponseA}.` : "Commentaire publié.");
          setNature("internal");
          setFocusDernier(true);
        },
        onError: (err) => {
          const phrase = refus(err, "Le commentaire n'a pas pu être publié. Ton texte est gardé.");
          setErreur(phrase);
          setNErreur((n) => n + 1);
          if (!estUnRefus(err)) return; // l'alerte suffit, une seule annonce
          annoncer(phrase);
          // La page est déjà rechargée : si le formulaire a disparu, le focus
          // va à la phrase « clos » ou au titre du fil ; sinon il reste en place.
          window.setTimeout(() => {
            if (document.getElementById("nouveau-commentaire")) return;
            (clos.current ?? titre.current)?.focus();
          });
        },
      },
    );
  };

  return (
    <>
    <References references={cible.references} />
    <section aria-labelledby="t-commentaires" className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 ref={titre} id="t-commentaires" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
          Commentaires
        </h2>
        {ecrire && <CloreLesCommentaires cible={cible} clos={cible.commentaires_clos} annoncer={annoncer} />}
      </div>
      {cible.commentaires.length === 0 ? (
        <p className="m-0 text-loam-600">Aucun commentaire.</p>
      ) : (
        <ol ref={liste} className="m-0 flex list-none flex-col gap-3 p-0">
          {cible.commentaires.map((c) => (
            <Commentaire
              key={c.id}
              c={c}
              hubId={cible.projet.hub_id}
              cles={cible.cles}
              annoncer={annoncer}
              onTrashed={() => titre.current?.focus()}
            />
          ))}
        </ol>
      )}

      {!ecrire ? null : cible.commentaires_clos ? (
        <p
          ref={clos}
          tabIndex={-1}
          className="m-0 rounded-lg border border-loam-200 bg-loam-50 px-3 py-2 text-sm text-loam-700 focus-visible:outline-2 focus-visible:outline-brand-600"
        >
          Les commentaires sont clos.
        </p>
      ) : (
        <form onSubmit={envoyer} className="flex flex-col gap-2 print:hidden" noValidate>
          <label htmlFor="nouveau-commentaire" className="text-sm font-bold text-loam-800">
            Ajouter un commentaire
          </label>
          <textarea
            ref={champ}
            id="nouveau-commentaire"
            value={texte}
            onChange={(e) => setTexte(e.target.value)}
            readOnly={commenter.isPending}
            rows={4}
            aria-describedby={erreur ? "aide-commentaire erreur-commentaire" : "aide-commentaire"}
            aria-invalid={erreur ? true : undefined}
            className="w-full rounded-lg border border-loam-300 bg-white p-3 text-base focus-visible:outline-2 focus-visible:outline-brand-600 sm:text-[15px]"
          />
          <p id="aide-commentaire" className="m-0 text-xs text-loam-600">
            Une ligne vide sépare les paragraphes ; les adresses web deviennent des liens. Pour citer quelqu'un, écris @ suivi de son identifiant (le début de
            son e-mail, avant le @), ou cite-le depuis l'ancienne version.
          </p>
          {reponseA && (
            <fieldset className="m-0 flex flex-col gap-1 border-0 p-0 text-[15px] text-loam-800">
              <legend className="mb-1 p-0 text-sm font-bold text-loam-800">Ce commentaire</legend>
              <label className="inline-flex min-h-11 items-center gap-2">
                <input type="radio" name="nature-commentaire" value="internal" checked={nature === "internal"} onChange={() => setNature("internal")} className="h-5 w-5 accent-brand-600" />
                Reste interne à l'équipe
              </label>
              <label className="inline-flex min-h-11 items-center gap-2 [overflow-wrap:anywhere]" data-testid="comment-kind-reply">
                <input type="radio" name="nature-commentaire" value="reply" checked={nature === "reply"} onChange={() => setNature("reply")} className="h-5 w-5 flex-none accent-brand-600" />
                <span className="min-w-0">Part aussi en réponse à {reponseA}</span>
              </label>
            </fieldset>
          )}
          {erreur && (
            <p key={nErreur} id="erreur-commentaire" role="alert" className="m-0 text-sm font-bold text-red-700">
              {erreur}
            </p>
          )}
          <NoteDuComposer note={note} />
          <div className="flex flex-wrap items-center gap-2">
            <button type="submit" aria-disabled={commenter.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
              {commenter.isPending ? "Publication…" : reponseA && nature === "reply" ? "Envoyer la réponse" : "Commenter"}
            </button>
            {note.possible && note.etat === "repos" && (
              <button ref={note.refs.micro} type="button" onClick={() => void note.demarrer()} className={`${bouton} gap-2 bg-white text-loam-800 ring-1 ring-inset ring-loam-300`}>
                <span aria-hidden="true">🎙</span>
                Enregistrer une note vocale
              </button>
            )}
          </div>
        </form>
      )}
    </section>
    </>
  );
}

function Commentaire({
  c, hubId, cles, annoncer, onTrashed,
}: {
  c: CommentaireDuRecording;
  hubId: number;
  cles: readonly QueryKey[];
  annoncer: Annoncer;
  onTrashed: () => void;
}) {
  const auteur = c.auteur?.name ?? "Quelqu'un";
  const client = useQueryClient();
  return (
    <CommentCard
      c={{
        id: c.id,
        body_html: c.body_html,
        boosts: c.boosts ?? [],
        can_boost: c.can_boost ?? false,
        can_edit: c.can_edit ?? false,
        can_trash: c.can_trash ?? false,
        bookmarked: c.bookmarked ?? false,
        notified: c.notified ?? [],
      }}
      author={auteur}
      authorLink={c.auteur?.id ? <NomDePersonne id={c.auteur.id} name={auteur} hubId={hubId} className="inline-flex min-h-11 items-center text-loam-800" /> : undefined}
      meta={
        <>
          <time dateTime={c.created_at}>{dateEtHeure(c.created_at)}</time>
          {c.nature === "inbound" && <span className="ml-2 rounded bg-brand-100 px-1.5 py-0.5 font-bold text-brand-700">Réponse reçue par e-mail</span>}
          {c.nature === "reply" && <span className="ml-2 rounded bg-humus-100 px-1.5 py-0.5 font-bold text-humus-700">Envoyé par e-mail</span>}
        </>
      }
      body={c.body_html && <div className={corpsRiche} dangerouslySetInnerHTML={{ __html: c.body_html }} />}
      extra={c.note_vocale && <LecteurNoteVocale note={c.note_vocale} />}
      hubId={hubId}
      // Chaque geste relit la page, comme les autres gestes du fil.
      relire={() => Promise.all(cles.map((queryKey) => client.invalidateQueries({ queryKey })))}
      announce={annoncer}
      onTrashed={onTrashed}
      sourceHtml={c.source_html}
      televerser={c.can_edit ? (f) => envoyerFichier(f, { hubId }) : undefined}
    />
  );
}

const jourCourt = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: FUSEAU }).format(new Date(iso));

// « Vu par » et « Pas encore vu » (v1 `shared/_readers`, sur la page d'un
// message) : le compteur déplie les deux listes. La règle (auteur et Nova
// exclus, les membres du projet seulement pour « Pas encore vu ») vient du
// serveur, la page ne la refait pas.
export function Lecteurs({ lecteurs }: { lecteurs: LecteursDuRecording | undefined }) {
  if (!lecteurs || (lecteurs.vus.length === 0 && lecteurs.pas_vus.length === 0)) return null;
  const { vus, pas_vus: pasVus } = lecteurs;
  const resume =
    vus.length > 0
      ? `Vu par ${vus.length}${pasVus.length > 0 ? ` · ${pasVus.length} pas encore vu${pasVus.length > 1 ? "s" : ""}` : ""}`
      : `Personne n'a encore vu ce message (sur ${pasVus.length})`;
  return (
    <details data-testid="lecteurs" className="mt-3 text-sm">
      <summary className="inline-flex min-h-11 cursor-pointer items-center text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">{resume}</summary>
      <div className="mt-1 flex flex-col gap-2 rounded-xl border border-loam-200 bg-white p-3">
        <section aria-label="Vu par">
          <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">Vu par · {vus.length}</h3>
          {vus.length === 0 ? (
            <p className="m-0 text-loam-600">Personne</p>
          ) : (
            <ul className="m-0 mt-1 flex max-h-48 list-none flex-col gap-1 overflow-y-auto p-0">
              {vus.map((v) => (
                <li key={v.id} className="flex items-baseline justify-between gap-3 text-loam-800">
                  <span className="min-w-0 [overflow-wrap:anywhere]">{v.name}</span>
                  <time dateTime={v.first_seen_at} title={`Vu pour la première fois le ${dateEtHeure(v.first_seen_at)}`} className="flex-none text-xs text-loam-600">
                    {jourCourt(v.first_seen_at)}
                  </time>
                </li>
              ))}
            </ul>
          )}
        </section>
        {pasVus.length > 0 && (
          <section aria-label="Pas encore vu">
            <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">Pas encore vu · {pasVus.length}</h3>
            <ul className="m-0 mt-1 flex max-h-48 list-none flex-col gap-1 overflow-y-auto p-0">
              {pasVus.map((p) => (
                <li key={p.id} className="text-loam-700 [overflow-wrap:anywhere]">
                  {p.name}
                </li>
              ))}
            </ul>
          </section>
        )}
      </div>
    </details>
  );
}
