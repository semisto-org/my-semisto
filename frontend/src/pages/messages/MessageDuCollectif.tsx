import { useCallback, useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { ApiError, api } from "../../api/client";
import { hubMessageKey, hubMessagesKey, useEpinglerDansLeCollectif, useMessageDuCollectif, type MessageDuCollectif as Donnees } from "../../api/hubMessages";
import { Avatar, AvatarStack } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { useSuivreRecording, type LecteursDuRecording } from "../../api/recordingThread";
import { useAnnonceDArrivee } from "../projet/annonceDArrivee";
import { GestesDeLElement } from "../projet/GestesDeLElement";
import { Commentaires, corpsRiche, dateEtHeure, type Annoncer, type Cible } from "../projet/FilDuRecording";

// La page d'un message de la section « Discussions » du collectif : la page d'un
// message de projet, hors projet. « Lu par » se lit par tous. Un message réservé à
// des groupes le dit en tête, en clair. Modifier : l'auteur ou un admin du hub ;
// épingler : les admins ; archiver : qui peut modifier.
//
// Mise en page (référence de design du 2026-12-16) : une colonne de lecture
// étroite, et à droite la restriction (dite une seule fois), « Lu par », les
// abonnés et tous les gestes en une liste.

const bouton =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";

export function MessageDuCollectif() {
  const { messageId } = useParams();
  const id = Number(messageId);
  const valide = Number.isInteger(id) && id > 0;
  const requete = useMessageDuCollectif(id);
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  const [annonce, setAnnonce] = useState("");
  const [texte, setTexte] = useState("");
  const minuteur = useRef<number | undefined>(undefined);
  const annoncer: Annoncer = useCallback((t) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  useAnnonceDArrivee(Boolean(donnees), titre, annoncer);

  // Ouvrir le message le marque lu, une fois par message affiché.
  const client = useQueryClient();
  const marquerLu = useMutation({
    mutationFn: (m: { id: number; hubId: number }) => api(`/recordings/${m.id}/read`, { method: "POST", hubId: m.hubId }),
    onSuccess: (_r, m) =>
      Promise.all([client.invalidateQueries({ queryKey: hubMessagesKey }), client.invalidateQueries({ queryKey: hubMessageKey(m.id) })]),
  });
  const marque = useRef<number | null>(null);
  useEffect(() => {
    if (!donnees || marque.current === donnees.message.id) return;
    marque.current = donnees.message.id;
    marquerLu.mutate({ id: donnees.message.id, hubId: donnees.projet.hub_id });
  }, [donnees, marquerLu]);

  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  const pret = Boolean(donnees) || introuvable || requete.isError;
  const focusPose = useRef(false);
  useEffect(() => {
    if (!pret || focusPose.current) return;
    focusPose.current = true;
    titre.current?.focus();
  }, [pret]);

  return (
    <div className="flex max-w-page flex-col gap-sections pb-reserve-bas pt-page-haut">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm print:hidden">
        <Link to="/messages" className="inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune">
          <span aria-hidden="true">←</span>
          Discussions
        </Link>
      </nav>

      <p role="status" className="sr-only">
        {annonce}
      </p>

      {introuvable ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-h1-mobile font-black leading-[1.1] text-encre focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]">
            Message introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Ce message est introuvable, ou il est réservé à des groupes dont tu ne fais pas partie.{" "}
            <Link to="/messages" className="font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
              Voir les discussions
            </Link>
          </p>
        </>
      ) : donnees ? (
        <Page donnees={donnees} titre={titre} annoncer={annoncer} texte={texte} setTexte={setTexte} />
      ) : requete.isError ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-h1-mobile font-black leading-[1.1] text-encre focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]">
            Message
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le message.</p>
            <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement du message…
        </p>
      )}
    </div>
  );
}

type PropsPage = { donnees: Donnees; titre: React.RefObject<HTMLHeadingElement | null>; annoncer: Annoncer; texte: string; setTexte: (t: string) => void };

function Page({ donnees, titre, annoncer, texte, setTexte }: PropsPage) {
  const { message } = donnees;
  const auteur = message.auteur?.name ?? "Quelqu'un";
  const cible: Cible = {
    ...donnees,
    genre: "message",
    recordingId: message.id,
    cles: [hubMessagesKey, hubMessageKey(message.id)],
  };
  return (
    <div className="flex flex-col gap-8 lg:flex-row lg:items-start lg:gap-10">
      <div className="flex min-w-0 max-w-[740px] flex-1 flex-col gap-8">
        <article className="rounded-carte bg-white p-6 shadow-card sm:px-11 sm:py-10">
          {(message.category || message.epingle || message.status === "archived") && (
            <div className="mb-3.5 flex flex-wrap items-center gap-2">
              {message.category && (
                <span className="rounded-full bg-tuile-lavande px-2.5 py-0.5 text-[12px] font-bold text-prune [overflow-wrap:anywhere]">{message.category.label}</span>
              )}
              {message.epingle && <span className="rounded-full bg-fond-vide px-2.5 py-0.5 text-[12px] font-bold text-encre-douce ring-1 ring-inset ring-encre/10">Épinglé</span>}
              {message.status === "archived" && <span className="rounded-full bg-fond-vide px-2.5 py-0.5 text-[12px] font-bold text-encre-douce ring-1 ring-inset ring-encre/10">Archivé</span>}
            </div>
          )}
          <h1 ref={titre} tabIndex={-1} data-free-title className="m-0 text-[30px] font-black leading-[1.12] tracking-[-.015em] text-encre [overflow-wrap:anywhere] focus:outline-none md:text-[38px]">
            {message.title}
          </h1>
          <p className="m-0 mt-4 flex flex-wrap items-center gap-2.5 text-sm text-texte-discret">
            <span aria-hidden="true">
              <Avatar name={auteur} size={32} />
            </span>
            <span className="[overflow-wrap:anywhere]">
              <span className="font-bold text-encre">{auteur}</span> · <time dateTime={message.created_at}>{dateEtHeure(message.created_at)}</time>
            </span>
          </p>

          {message.body_html ? (
            <div className={`${corpsRiche} mt-7 md:text-[17px] md:leading-[1.7]`} dangerouslySetInnerHTML={{ __html: message.body_html }} />
          ) : (
            <p className="m-0 mt-7 italic text-texte-discret">Ce message n'a pas de texte.</p>
          )}
        </article>

        <Commentaires cible={cible} annoncer={annoncer} texte={texte} setTexte={setTexte} compact />
      </div>

      <aside aria-label="À propos de ce message" className="flex w-full flex-col gap-4 lg:sticky lg:top-6 lg:w-[300px] lg:flex-none">
        {message.groupes.length > 0 && (
          <div role="note" className={`flex gap-2.5 px-4 py-3.5 ${encart}`}>
            <span className="mt-0.5 flex-none text-encre-douce">
              <Icon name="cadenas" size={18} />
            </span>
            <p className="m-0 text-sm leading-normal text-encre-douce [overflow-wrap:anywhere]">
              <span className="font-bold text-encre">Réservé {message.groupes.length > 1 ? "aux groupes" : "au groupe"} {message.groupes.map((g) => g.name).join(", ")}.</span>{" "}
              Seuls {message.groupes.length > 1 ? "leurs" : "ses"} membres le lisent.
            </p>
          </div>
        )}

        <div className={`flex flex-col gap-3.5 p-4 ${encart}`}>
          <LuPar lecteurs={donnees.lecteurs} />
          <Suivre cible={cible} annoncer={annoncer} />
        </div>

        <div className={`flex flex-col p-1.5 ${encart}`}>
          <Gestes donnees={donnees} annoncer={annoncer} />
          <GestesDeLElement recordingId={message.id} hubId={donnees.projet.hub_id} annoncer={annoncer} nom="ce message" colonne />
        </div>
      </aside>
    </div>
  );
}

const encart = "rounded-2xl bg-white ring-1 ring-inset ring-encre/10";
const surTitre = "m-0 text-[12px] font-black uppercase tracking-[.1em] text-texte-discret";

// « Lu par 3 sur 4 » : les visages de qui l'a vu, et le détail en dépliant.
function LuPar({ lecteurs }: { lecteurs: LecteursDuRecording | undefined }) {
  if (!lecteurs || (lecteurs.vus.length === 0 && lecteurs.pas_vus.length === 0)) return null;
  const { vus, pas_vus: pasVus } = lecteurs;
  const total = vus.length + pasVus.length;
  return (
    <section aria-labelledby="t-lu-par" data-testid="lecteurs" className="flex flex-col gap-2 border-b border-encre/10 pb-3.5">
      <h2 id="t-lu-par" className={surTitre}>
        Lu par {vus.length} sur {total}
      </h2>
      <details className="text-sm">
        <summary className="flex min-h-11 cursor-pointer list-none items-center gap-2 rounded-lg focus-visible:outline-2 focus-visible:outline-prune md:min-h-8 [&::-webkit-details-marker]:hidden">
          {vus.length > 0 && <AvatarStack names={vus.map((v) => v.name)} max={6} size={28} />}
          <span className="text-[13px] text-texte-discret underline decoration-encre/20 underline-offset-2">
            {pasVus.length === 0 ? "Tout le monde l'a lu" : pasVus.length === 1 ? `${pasVus[0]?.name ?? "Une personne"} pas encore` : `${pasVus.length} pas encore`}
          </span>
        </summary>
        <ul className="m-0 mt-2 flex max-h-48 list-none flex-col gap-1 overflow-y-auto p-0">
          {vus.map((v) => (
            <li key={v.id} className="flex items-baseline justify-between gap-3 text-encre">
              <span className="min-w-0 [overflow-wrap:anywhere]">{v.name}</span>
              <time dateTime={v.first_seen_at} className="flex-none text-xs text-texte-discret">
                {dateEtHeure(v.first_seen_at)}
              </time>
            </li>
          ))}
          {pasVus.map((p) => (
            <li key={p.id} className="text-texte-discret [overflow-wrap:anywhere]">
              {p.name} <span className="text-xs">(pas encore lu)</span>
            </li>
          ))}
        </ul>
      </details>
    </section>
  );
}

// « Abonnés » : qui est prévenu à chaque commentaire, et le bouton pour suivre.
function Suivre({ cible, annoncer }: { cible: Cible; annoncer: Annoncer }) {
  const suivre = useSuivreRecording(cible.recordingId, cible.cles);
  const [erreur, setErreur] = useState<string | null>(null);
  const noms = cible.abonnes.map((a) => a.name);
  const phrase =
    noms.length === 0
      ? "Personne n'est prévenu des commentaires."
      : noms.length <= 2
        ? `${noms.join(" et ")} ${noms.length > 1 ? "sont prévenus" : "est prévenu"} à chaque commentaire.`
        : `${noms.length} personnes sont prévenues à chaque commentaire.`;
  return (
    <section aria-labelledby="t-abonnes" className="flex flex-col gap-2.5">
      <h2 id="t-abonnes" className={surTitre}>
        Abonnés
      </h2>
      <p className="m-0 text-sm leading-normal text-encre-douce [overflow-wrap:anywhere]">{phrase}</p>
      {cible.projet.writable && (
        <button
          type="button"
          data-suivre
          aria-pressed={cible.abonne}
          aria-disabled={suivre.isPending || undefined}
          onClick={() => {
            if (suivre.isPending) return;
            setErreur(null);
            const voulu = !cible.abonne;
            suivre.mutate(
              { hubId: cible.projet.hub_id, suivre: voulu },
              {
                onSuccess: () => annoncer(voulu ? "Tu suis ce message." : "Tu ne suis plus ce message."),
                onError: () => setErreur("Le changement n'a pas pu être enregistré."),
              },
            );
          }}
          className={`${bouton} self-start ${cible.abonne ? "bg-white text-encre ring-1 ring-inset ring-encre/15" : "bg-encre text-white"} aria-disabled:opacity-60 print:hidden`}
        >
          <Icon name={cible.abonne ? "sourdine" : "cloche"} size={16} />
          {cible.abonne ? "Ne plus suivre" : "Suivre ce message"}
        </button>
      )}
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </section>
  );
}

const PIN_CAP = "Dix messages épinglés au maximum : désépingle d'abord.";

function Gestes({ donnees, annoncer }: { donnees: Donnees; annoncer: Annoncer }) {
  const { message, projet, admin } = donnees;
  const client = useQueryClient();
  const epingler = useEpinglerDansLeCollectif(message.id);
  const archiver = useMutation({
    mutationFn: (a: boolean) => api(`/recordings/${message.id}/${a ? "archive" : "restore"}`, { method: "POST", hubId: projet.hub_id }),
    onSettled: () =>
      Promise.all([client.invalidateQueries({ queryKey: hubMessagesKey }), client.invalidateQueries({ queryKey: hubMessageKey(message.id) })]),
  });
  const [erreur, setErreur] = useState<string | null>(null);
  const occupe = epingler.isPending || archiver.isPending;
  const archive = message.status === "archived";
  if (!donnees.edit && !admin) return null;

  return (
    <div className="flex flex-col gap-1 border-b border-encre/10 pb-1.5 mb-1.5 print:hidden">
      <ul aria-label="Gestes sur le message" className="m-0 flex list-none flex-col p-0">
        {donnees.edit && (
          <li>
            <Link to={`/messages/${message.id}/edit`} className={`${ligne} no-underline`}>
              <Icon name="crayon" size={16} />
              Modifier
            </Link>
          </li>
        )}
        {admin && (
          <li>
            <button
              type="button"
              aria-disabled={occupe || undefined}
              onClick={() => {
                if (occupe) return;
                const voulu = !message.epingle;
                epingler.mutate(voulu, {
                  onSuccess: () => {
                    setErreur(null);
                    annoncer(voulu ? "Message épinglé en tête des messages." : "Message désépinglé.");
                  },
                  onError: (e) => setErreur(e instanceof ApiError && e.code === "pin_cap" ? PIN_CAP : "L'épinglage n'a pas pu être enregistré."),
                });
              }}
              className={ligne}
            >
              {EPINGLE}
              {message.epingle ? "Désépingler" : "Épingler en tête"}
            </button>
          </li>
        )}
        {donnees.edit && (
          <li>
            <button
              type="button"
              aria-disabled={occupe || undefined}
              onClick={() => {
                if (occupe) return;
                archiver.mutate(!archive, {
                  onSuccess: () => {
                    setErreur(null);
                    annoncer(archive ? "Message restauré." : "Message archivé.");
                  },
                  onError: () => setErreur(archive ? "Le message n'a pas pu être restauré." : "Le message n'a pas pu être archivé."),
                });
              }}
              className={ligne}
            >
              <Icon name={archive ? "restaurer" : "dossier"} size={16} />
              {archive ? "Restaurer" : "Archiver"}
            </button>
          </li>
        )}
      </ul>
      {erreur && (
        <p role="alert" className="m-0 px-3 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}

const ligne =
  "flex min-h-11 w-full items-center gap-3 rounded-[10px] px-3 text-left text-[14px] font-bold text-encre hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60 md:min-h-10 [&_svg]:text-encre-douce";

const EPINGLE = (
  <svg aria-hidden="true" viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
    <path d="M12 17v5M9 3h6l-1 6 3 3v2H7v-2l3-3z" />
  </svg>
);
