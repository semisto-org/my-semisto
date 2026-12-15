import { AideContextuelle } from "../../ui/AideContextuelle";
import { useQueryClient, type QueryKey } from "@tanstack/react-query";
import { LecteurNoteVocale, NoteDuComposer, noteEnAttente, useNoteVocale } from "../messagerie/Pieces";
import { useEffect, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { envoyerFichier } from "../../api/envoiDirect";
import {
  useClorreCommentaires,
  useCommenterRecording,
  useSuivreRecording,
  type CommentaireDuRecording,
  type FilDuRecording,
  type LecteursDuRecording,
  type ReferenceDuRecording,
} from "../../api/recordingThread";
import { CommentCard } from "../../components/CommentCard";
import { useAtteindreLeCommentaire } from "../../lib/atteindreLeCommentaire";
import { FUSEAU } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { NomDePersonne } from "../../components/NomDePersonne";
import { EditeurDocument, type EditeurHandle } from "../messagerie/EditeurRiche";
import { texteDe } from "../messagerie/riche";

// Le fil d'une page v2 (un message, un document) : les abonnés et « Suivre »,
// le fil de commentaires et son composeur. Les gestes passent par la spine,
// dans le hub du projet ; `cles` dit quelles requêtes recharger.

// Ce qu'il faut pour un geste sur le fil d'un élément (clore les commentaires).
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

const bouton = "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-prune";

export const corpsRiche =
  "min-w-0 text-[15px] leading-relaxed text-encre [overflow-wrap:anywhere] [&_a]:font-bold [&_a]:text-prune [&_a]:underline [&_blockquote]:border-l-4 [&_blockquote]:border-encre/10 [&_blockquote]:pl-3 [&_h2]:text-lg [&_h2]:font-bold [&_h3]:font-bold [&_img]:h-auto [&_img]:max-w-full [&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:my-2 [&_pre]:overflow-x-auto [&_pre]:rounded-lg [&_pre]:bg-fond-vide [&_pre]:p-3 [&_ul]:list-disc [&_ul]:pl-6";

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
        className={`${bouton} bg-white text-encre ring-1 ring-inset ring-encre/14 aria-disabled:opacity-60 print:hidden`}
      >
        {clos ? "Rouvrir les commentaires" : "Clore les commentaires"}
      </button>
      {erreur && (
        <p key={nErreur} role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </>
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
    <div className="mt-5 flex flex-col gap-2 border-t border-encre/10 pt-4">
      <div className="flex flex-wrap items-center gap-3">
        {cible.projet.writable && (
          <button
            type="button"
            data-suivre
            aria-pressed={cible.abonne}
            aria-disabled={suivre.isPending || undefined}
            onClick={basculer}
            className={`${bouton} gap-2 ${cible.abonne ? "bg-encre text-white" : "bg-white text-encre ring-1 ring-inset ring-prune/40"} aria-disabled:opacity-60 print:hidden`}
          >
            {cible.abonne && <span aria-hidden="true">✓</span>}
            Suivre {ceGenre(cible.genre)}
          </button>
        )}
        <p ref={phrase} tabIndex={-1} className="m-0 text-sm text-encre-douce focus:outline-none">
          {prevenus(cible.abonnes.length)}
        </p>
      </div>
      {cible.abonnes.length > 0 && (
        <details className="text-sm">
          <summary className="inline-flex min-h-11 cursor-pointer items-center text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
            Voir les abonnés
          </summary>
          <ul className="m-0 flex list-none flex-wrap gap-x-4 gap-y-1 p-0">
            {cible.abonnes.map((a, i) => (
              <li key={a.id ?? i} className="text-encre-douce [overflow-wrap:anywhere]">
                {a.name}
              </li>
            ))}
          </ul>
        </details>
      )}
      {erreur && cible.projet.writable && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}

// « Suivre cette liste » au niveau des commentaires, avec son aide : suivre, c'est être prévenu à chaque commentaire.
function SuivreLeFil({ cible, annoncer }: { cible: Cible; annoncer: Annoncer }) {
  const suivre = useSuivreRecording(cible.recordingId, cible.cles);
  const [erreur, setErreur] = useState<string | null>(null);
  if (!cible.projet.writable) return null;
  const basculer = () => {
    if (suivre.isPending) return;
    setErreur(null);
    const voulu = !cible.abonne;
    suivre.mutate(
      { hubId: cible.projet.hub_id, suivre: voulu },
      {
        onSuccess: () => annoncer(voulu ? `Tu suis ${ceGenre(cible.genre)}.` : `Tu ne suis plus ${ceGenre(cible.genre)}.`),
        onError: (e) => setErreur(refus(e, "Le changement n'a pas pu être enregistré.")),
      },
    );
  };
  return (
    <div className="flex flex-wrap items-center gap-2 print:hidden">
      <button
        type="button"
        data-suivre
        aria-pressed={cible.abonne}
        aria-disabled={suivre.isPending || undefined}
        onClick={basculer}
        className={`${bouton} gap-2 ${cible.abonne ? "bg-encre text-white" : "bg-white text-encre ring-1 ring-inset ring-encre/14"} aria-disabled:opacity-60`}
      >
        {cible.abonne && <span aria-hidden="true">✓</span>}
        Suivre {ceGenre(cible.genre)}
      </button>
      <AideContextuelle label={`Que veut dire suivre ${ceGenre(cible.genre)} ?`}>
        Suivre {ceGenre(cible.genre)}, c'est être prévenu à chaque nouveau commentaire publié.
      </AideContextuelle>
      {erreur && (
        <p role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}

export { idDuCommentaireDuLien } from "../../lib/atteindreLeCommentaire";

type PropsCommentaires = {
  cible: Cible;
  annoncer: Annoncer;
  texte: string;
  setTexte: (t: string) => void;
  // Sous un e-mail transféré dont l'expéditeur est connu : le commentaire peut
  // aussi lui partir en réponse (v1 `inbox_forwards/_comment_kind_fields`).
  reponseA?: string | null;
  // « suivre » : à la place de « Clore les commentaires », le bouton pour suivre l'élément
  // et son aide (la page d'une liste de tâches).
  gesteDuFil?: "clore" | "suivre";
};

// « Référencé dans » (v1 `shared/_recording_references`) : chaque endroit qui lie cet
// élément. La phrase sur la portée est dite même quand la liste est courte : sans
// elle, une liste incomplète passerait pour la liste entière.
export function References({ references }: { references: ReferenceDuRecording[] | undefined }) {
  if (!references || references.length === 0) return null;
  return (
    <section aria-labelledby="t-references" className="flex flex-col gap-2">
      <h2 id="t-references" className="m-0 text-lg font-bold text-encre">
        Références
      </h2>
      <ul className="m-0 flex list-none flex-col gap-1 p-0 text-[15px]">
        {references.map((r, i) => (
          <li key={`${r.id}-${i}`}>
            Mentionné dans{" "}
            <a href={ouvrirRecording(r.id)} className="inline-flex min-h-11 items-center font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
              « {r.titre} »
            </a>{" "}
            <span className="text-texte-discret">
              · {r.genre} · {r.projet}
            </span>
          </li>
        ))}
      </ul>
      <p className="m-0 text-xs text-texte-discret">Tu ne vois que les références venant de projets auxquels tu as accès.</p>
    </section>
  );
}

export function Commentaires({ cible, annoncer, texte, setTexte, reponseA, gesteDuFil = "clore" }: PropsCommentaires) {
  const commenter = useCommenterRecording(cible.recordingId, cible.cles);
  // La note vocale du commentaire (v1 `shared/_voice_recorder`) : enregistrée,
  // envoyée tout de suite, elle part avec le texte, ou seule.
  const note = useNoteVocale(cible.projet.hub_id, annoncer, "commentaire");
  const [erreur, setErreur] = useState<string | null>(null);
  // Change à chaque refus : la même phrase deux fois de suite est redite.
  const [nErreur, setNErreur] = useState(0);
  const editeur = useRef<EditeurHandle>(null);
  const [focusDernier, setFocusDernier] = useState(false);
  const liste = useRef<HTMLOListElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const clos = useRef<HTMLParagraphElement>(null);
  const ecrire = cible.projet.writable;
  const [nature, setNature] = useState<"internal" | "reply">("internal");

  // Le lien direct `#comment-<id>` : défilement et focus sur le commentaire.
  useAtteindreLeCommentaire(cible.commentaires);

  // Le commentaire publié, une fois la page rechargée : le focus va sur lui.
  useEffect(() => {
    if (!focusDernier) return;
    liste.current?.querySelector<HTMLElement>("li:last-child")?.focus();
    setFocusDernier(false);
  }, [focusDernier, cible.commentaires.length]);

  // The parent keeps the draft so a failed reload can put it back. The editor
  // applies `initial` only on mount, so an external wipe still has to clear it.
  useEffect(() => {
    if (texte !== "") return;
    if (texteDe(editeur.current?.html() ?? "")) editeur.current?.vider();
  }, [texte]);

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (commenter.isPending) return;
    const attente = noteEnAttente(note);
    if (attente) {
      setErreur(attente);
      setNErreur((n) => n + 1);
      return;
    }
    const html = editeur.current?.html() ?? "";
    if (!texteDe(html) && !note.signedId) {
      // Le focus sur le champ fait entendre aria-invalid et la phrase liée.
      setErreur("Écris ton commentaire ou enregistre une note vocale avant de le publier.");
      setNErreur((n) => n + 1);
      editeur.current?.focus();
      return;
    }
    setErreur(null);
    commenter.mutate(
      { hubId: cible.projet.hub_id, html: texteDe(html) ? html : "", noteVocale: note.signedId, ...(reponseA ? { kind: nature } : {}) },
      {
        onSuccess: () => {
          setTexte("");
          editeur.current?.vider();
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
        <h2 ref={titre} id="t-commentaires" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
          Commentaires
        </h2>
        {gesteDuFil === "suivre" ? (
          <SuivreLeFil cible={cible} annoncer={annoncer} />
        ) : (
          ecrire && <CloreLesCommentaires cible={cible} clos={cible.commentaires_clos} annoncer={annoncer} />
        )}
      </div>
      {cible.commentaires.length === 0 ? (
        <p className="m-0 text-texte-discret">Aucun commentaire.</p>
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
          className="m-0 rounded-lg border border-encre/10 bg-fond-vide px-3 py-2 text-sm text-encre-douce focus-visible:outline-2 focus-visible:outline-prune"
        >
          Les commentaires sont clos.
        </p>
      ) : (
        <form onSubmit={envoyer} className="flex flex-col gap-2 print:hidden" noValidate>
          <span id="nouveau-commentaire-libelle" className="text-sm font-bold text-encre">
            Ajouter un commentaire
          </span>
          <div className="min-w-0">
            <EditeurDocument
              ref={editeur}
              id="nouveau-commentaire"
              label="Ajouter un commentaire"
              labelledBy="nouveau-commentaire-libelle"
              invalid={erreur ? true : undefined}
              describedBy={erreur ? "aide-commentaire erreur-commentaire" : "aide-commentaire"}
              initial={texte}
              onChange={setTexte}
            />
          </div>
          <p id="aide-commentaire" className="m-0 text-xs text-texte-discret">
            La barre met en forme le commentaire. Pour citer quelqu'un, écris @ suivi de son identifiant (le début de son e-mail, avant le @).
          </p>
          {reponseA && (
            <fieldset className="m-0 flex flex-col gap-1 border-0 p-0 text-[15px] text-encre">
              <legend className="mb-1 p-0 text-sm font-bold text-encre">Ce commentaire</legend>
              <label className="inline-flex min-h-11 items-center gap-2">
                <input type="radio" name="nature-commentaire" value="internal" checked={nature === "internal"} onChange={() => setNature("internal")} className="h-5 w-5 accent-prune" />
                Reste interne à l'équipe
              </label>
              <label className="inline-flex min-h-11 items-center gap-2 [overflow-wrap:anywhere]" data-testid="comment-kind-reply">
                <input type="radio" name="nature-commentaire" value="reply" checked={nature === "reply"} onChange={() => setNature("reply")} className="h-5 w-5 flex-none accent-prune" />
                <span className="min-w-0">Part aussi en réponse à {reponseA}</span>
              </label>
            </fieldset>
          )}
          {erreur && (
            <p key={nErreur} id="erreur-commentaire" role="alert" className="m-0 text-sm font-bold text-alerte">
              {erreur}
            </p>
          )}
          <NoteDuComposer note={note} />
          <div className="flex flex-wrap items-center gap-2">
            <button type="submit" aria-disabled={commenter.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
              {commenter.isPending ? "Publication…" : reponseA && nature === "reply" ? "Envoyer la réponse" : "Commenter"}
            </button>
            {note.possible && note.etat === "repos" && (
              <button ref={note.refs.micro} type="button" onClick={() => void note.demarrer()} className={`${bouton} gap-2 bg-white text-encre ring-1 ring-inset ring-encre/14`}>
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
      authorLink={c.auteur?.id ? <NomDePersonne id={c.auteur.id} name={auteur} hubId={hubId} className="inline-flex min-h-11 items-center text-encre" /> : undefined}
      meta={
        <>
          <time dateTime={c.created_at}>{dateEtHeure(c.created_at)}</time>
          {c.nature === "inbound" && <span className="ml-2 rounded bg-tuile-lavande px-1.5 py-0.5 font-bold text-prune">Réponse reçue par e-mail</span>}
          {c.nature === "reply" && <span className="ml-2 rounded bg-tuile-ble px-1.5 py-0.5 font-bold text-ton-attention">Envoyé par e-mail</span>}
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
      <summary className="inline-flex min-h-11 cursor-pointer items-center text-prune underline focus-visible:outline-2 focus-visible:outline-prune">{resume}</summary>
      <div className="mt-1 flex flex-col gap-2 rounded-xl border border-encre/10 bg-white p-3">
        <section aria-label="Vu par">
          <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Vu par · {vus.length}</h3>
          {vus.length === 0 ? (
            <p className="m-0 text-texte-discret">Personne</p>
          ) : (
            <ul className="m-0 mt-1 flex max-h-48 list-none flex-col gap-1 overflow-y-auto p-0">
              {vus.map((v) => (
                <li key={v.id} className="flex items-baseline justify-between gap-3 text-encre">
                  <span className="min-w-0 [overflow-wrap:anywhere]">{v.name}</span>
                  <time dateTime={v.first_seen_at} title={`Vu pour la première fois le ${dateEtHeure(v.first_seen_at)}`} className="flex-none text-xs text-texte-discret">
                    {jourCourt(v.first_seen_at)}
                  </time>
                </li>
              ))}
            </ul>
          )}
        </section>
        {pasVus.length > 0 && (
          <section aria-label="Pas encore vu">
            <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Pas encore vu · {pasVus.length}</h3>
            <ul className="m-0 mt-1 flex max-h-48 list-none flex-col gap-1 overflow-y-auto p-0">
              {pasVus.map((p) => (
                <li key={p.id} className="text-encre-douce [overflow-wrap:anywhere]">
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
