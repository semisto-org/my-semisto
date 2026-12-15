import { useCallback, useEffect, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { ApiError, api } from "../../api/client";
import { hubMessageKey, hubMessagesKey, useEpinglerDansLeCollectif, useMessageDuCollectif, type MessageDuCollectif as Donnees } from "../../api/hubMessages";
import { Avatar } from "../../ui/Avatar";
import { useAnnonceDArrivee } from "../projet/annonceDArrivee";
import { GestesDeLElement } from "../projet/GestesDeLElement";
import { Abonnes, Commentaires, Lecteurs, corpsRiche, dateEtHeure, type Annoncer, type Cible } from "../projet/FilDuRecording";
import { PastilleRestreinte } from "./MessagesDuCollectif";

// La page d'un message de la section « Messages » du collectif : la page d'un
// message de projet, hors projet. « Lu par » se lit par tous. Un message réservé à
// des groupes le dit en tête, en clair. Modifier : l'auteur ou un admin du hub ;
// épingler : les admins ; archiver : qui peut modifier.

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
          Messages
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
              Voir les messages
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
    <>
      <article className="rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
        {message.groupes.length > 0 && (
          <div role="note" className="mb-4 flex gap-3 rounded-xl border border-ton-attention/20 bg-tuile-ble/60 px-4 py-3 text-sm text-encre-douce">
            <svg aria-hidden="true" viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" className="mt-0.5 flex-none text-ton-attention">
              <path d="M7 11V8a5 5 0 0 1 10 0v3M5 11h14v10H5z" />
            </svg>
            <p className="m-0">
              <span className="font-bold text-encre">Accès restreint.</span> Ce message n'est visible que par les membres de{" "}
              {message.groupes.length > 1 ? "ces groupes" : "ce groupe"} : <span className="font-bold text-encre">{message.groupes.map((g) => g.name).join(", ")}</span>.
            </p>
          </div>
        )}
        <div className="flex flex-wrap items-center gap-2">
          {message.category && (
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune [overflow-wrap:anywhere]">{message.category.label}</span>
          )}
          <PastilleRestreinte groupes={message.groupes} />
          {message.epingle && <span className="rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-bold text-ton-attention">Épinglé</span>}
          {message.status === "archived" && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Archivé</span>}
        </div>
        <h1 ref={titre} tabIndex={-1} className="m-0 mt-2 [overflow-wrap:anywhere] m-0 text-h1-mobile font-black leading-[1.1] text-encre focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]">
          {message.title}
        </h1>
        <p className="m-0 mt-2 flex flex-wrap items-center gap-2 text-sm text-texte-discret">
          <span aria-hidden="true">
            <Avatar name={auteur} size={28} />
          </span>
          <span className="[overflow-wrap:anywhere]">
            <span className="font-bold text-encre">{auteur}</span> · <time dateTime={message.created_at}>{dateEtHeure(message.created_at)}</time>
          </span>
        </p>

        {message.body_html ? (
          <div className={`${corpsRiche} mt-4`} dangerouslySetInnerHTML={{ __html: message.body_html }} />
        ) : (
          <p className="m-0 mt-4 italic text-texte-discret">Ce message n'a pas de texte.</p>
        )}

        <Abonnes cible={cible} annoncer={annoncer} />

        <Lecteurs lecteurs={donnees.lecteurs} />
      </article>

      <Gestes donnees={donnees} annoncer={annoncer} />

      <GestesDeLElement recordingId={message.id} hubId={donnees.projet.hub_id} annoncer={annoncer} nom="ce message" />

      <Commentaires cible={cible} annoncer={annoncer} texte={texte} setTexte={setTexte} />
    </>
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
    <div className="flex flex-col gap-2 print:hidden">
      <ul aria-label="Gestes sur le message" className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
        {donnees.edit && (
          <li>
            <Link to={`/messages/${message.id}/edit`} className={`${bouton} bg-white text-encre no-underline ring-1 ring-inset ring-prune/40`}>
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
              className={`${bouton} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`}
            >
              {message.epingle ? "Désépingler" : "Épingler"}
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
              className={`${bouton} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`}
            >
              {archive ? "Restaurer" : "Archiver"}
            </button>
          </li>
        )}
      </ul>
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}
