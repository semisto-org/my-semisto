import type { QueryKey } from "@tanstack/react-query";
import { useEffect, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { useCommenterRecording, useSuivreRecording, type CommentaireDuRecording, type FilDuRecording } from "../../api/recordingThread";
import { FUSEAU } from "../../lib/dates";
import { NomDePersonne } from "../../components/NomDePersonne";
import { Avatar } from "../../ui/Avatar";

// Le fil d'une page v2 (un message, un document) : les boosts, les abonnés et
// « Suivre », le fil de commentaires et son composeur. Les gestes passent par
// la spine, dans le hub du projet ; `cles` dit quelles requêtes recharger.

export type Cible = FilDuRecording & {
  projet: { hub_id: number; writable: boolean };
  recordingId: number;
  cles: readonly QueryKey[];
  // « Suivre ce message », « Suivre ce document », « Suivre ce fichier », « Suivre cette liste », « Suivre cette page ».
  genre: "message" | "document" | "fichier" | "lien" | "liste" | "e-mail" | "page" | "carte" | "colonne" | "instantané";
};

// « ce message », « cette liste ».
const ceGenre = (genre: Cible["genre"]) => `${genre === "liste" || genre === "page" || genre === "carte" || genre === "colonne" ? "cette" : genre === "e-mail" || genre === "instantané" ? "cet" : "ce"} ${genre}`;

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

export function Boosts({ boosts }: { boosts: FilDuRecording["boosts"] }) {
  if (boosts.length === 0) return null;
  return (
    <ul aria-label="Boosts" className="m-0 mt-5 flex list-none flex-wrap gap-2 p-0">
      {boosts.map((b) => (
        <li key={b.id} className="inline-flex items-center gap-1 rounded-full bg-loam-50 px-2.5 py-1 text-sm ring-1 ring-inset ring-loam-200">
          <span>{b.content}</span>
          <span className="text-xs text-loam-700 [overflow-wrap:anywhere]">{b.auteur?.name ?? "Quelqu'un"}</span>
        </li>
      ))}
    </ul>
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
            className={`${bouton} gap-2 ${cible.abonne ? "bg-brand-600 text-white" : "bg-white text-brand-800 ring-1 ring-inset ring-brand-300"} aria-disabled:opacity-60`}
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

type PropsCommentaires = {
  cible: Cible;
  annoncer: Annoncer;
  texte: string;
  setTexte: (t: string) => void;
  // Sous un e-mail transféré dont l'expéditeur est connu : le commentaire peut
  // aussi lui partir en réponse (v1 `inbox_forwards/_comment_kind_fields`).
  reponseA?: string | null;
};

export function Commentaires({ cible, annoncer, texte, setTexte, reponseA }: PropsCommentaires) {
  const commenter = useCommenterRecording(cible.recordingId, cible.cles);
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

  // Le commentaire publié, une fois la page rechargée : le focus va sur lui.
  useEffect(() => {
    if (!focusDernier) return;
    liste.current?.querySelector<HTMLElement>("li:last-child")?.focus();
    setFocusDernier(false);
  }, [focusDernier, cible.commentaires.length]);

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (commenter.isPending) return;
    if (!texte.trim()) {
      // Le focus sur le champ fait entendre aria-invalid et la phrase liée.
      setErreur("Écris ton commentaire avant de le publier.");
      setNErreur((n) => n + 1);
      champ.current?.focus();
      return;
    }
    setErreur(null);
    commenter.mutate(
      { hubId: cible.projet.hub_id, texte, ...(reponseA ? { kind: nature } : {}) },
      {
        onSuccess: () => {
          setTexte("");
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
    <section aria-labelledby="t-commentaires" className="flex flex-col gap-3">
      <h2 ref={titre} id="t-commentaires" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
        Commentaires
      </h2>
      {cible.commentaires.length === 0 ? (
        <p className="m-0 text-loam-600">Aucun commentaire.</p>
      ) : (
        <ol ref={liste} className="m-0 flex list-none flex-col gap-3 p-0">
          {cible.commentaires.map((c) => (
            <Commentaire key={c.id} c={c} hubId={cible.projet.hub_id} />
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
        <form onSubmit={envoyer} className="flex flex-col gap-2" noValidate>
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
          <div>
            <button type="submit" aria-disabled={commenter.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
              {commenter.isPending ? "Publication…" : reponseA && nature === "reply" ? "Envoyer la réponse" : "Commenter"}
            </button>
          </div>
        </form>
      )}
    </section>
  );
}

function Commentaire({ c, hubId }: { c: CommentaireDuRecording; hubId: number }) {
  const auteur = c.auteur?.name ?? "Quelqu'un";
  return (
    <li tabIndex={-1} className="flex gap-3 rounded-xl border border-loam-200 bg-white p-4 focus-visible:outline-2 focus-visible:outline-brand-600">
      <span aria-hidden="true" className="flex-none">
        <Avatar name={auteur} size={32} />
      </span>
      <div className="min-w-0 flex-1">
        <div className="text-xs text-loam-600 [overflow-wrap:anywhere]">
          {c.auteur?.id ? (
            <NomDePersonne id={c.auteur.id} name={auteur} hubId={hubId} className="inline-flex min-h-11 items-center text-loam-800" />
          ) : (
            <span className="font-bold text-loam-800">{auteur}</span>
          )}{" "}
          · <time dateTime={c.created_at}>{dateEtHeure(c.created_at)}</time>
          {c.nature === "inbound" && <span className="ml-2 rounded bg-brand-100 px-1.5 py-0.5 font-bold text-brand-700">Réponse reçue par e-mail</span>}
          {c.nature === "reply" && <span className="ml-2 rounded bg-humus-100 px-1.5 py-0.5 font-bold text-humus-700">Envoyé par e-mail</span>}
        </div>
        {c.body_html && <div className={corpsRiche} dangerouslySetInnerHTML={{ __html: c.body_html }} />}
        {c.note_vocale && <p className="m-0 mt-2 text-sm text-loam-700">Ce commentaire porte une note vocale : écoute-la dans l'ancienne version.</p>}
      </div>
    </li>
  );
}
