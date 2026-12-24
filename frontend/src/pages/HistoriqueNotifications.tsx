import { useRef, useState, type ReactNode } from "react";
import { Link } from "react-router";
import { useGesteHistorique, useHistoriqueNotifications, type GesteHistorique, type LigneHistorique } from "../api/myNotifications";
import { ilYa } from "../lib/dates";
import { ouvrirMention, ouvrirProjet } from "../lib/v1";
import { Echec, echecInitial } from "../ui/Echec";
import { Breadcrumb } from "../ui/Navigation";

// « Historique des notifications » (v2), d'après la v1 `/notifications` : tout ce
// que ce hub t'a signalé, « Nouveautés pour toi » (non lu, rangé par projet) puis
// « Précédentes » (lu). Suivre une ligne la marque lue (comme en v1), « ✕ » la
// marque lue sans l'ouvrir, « Marquer comme non lue » la rend, « Arrêter les
// notifications » désabonne du fil, « Tout marquer lu » vide le hub ou un projet.
// La Messagerie a sa place (son badge) : elle n'est pas dans cette liste.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-3 text-[15px] font-bold ${focus}`;
const secondaire = `${bouton} border border-encre/14 bg-white text-encre hover:bg-survol-liste aria-disabled:cursor-wait`;
const carte = "rounded-2xl border border-encre/10 bg-white shadow-sm";

// « Julie », « Julie et Tom », « Julie, Tom et 2 autres ».
function qui(l: LigneHistorique) {
  if (l.acteurs.length === 0) return "";
  const reste = l.acteurs_total - l.acteurs.length;
  if (reste > 0) return `${l.acteurs.join(", ")} et ${reste} autre${reste > 1 ? "s" : ""}`;
  if (l.acteurs.length === 1) return l.acteurs[0]!;
  return `${l.acteurs.slice(0, -1).join(", ")} et ${l.acteurs[l.acteurs.length - 1]}`;
}
const phraseComplete = (l: LigneHistorique) => [qui(l), l.phrase].filter(Boolean).join(" ");

// Outside a project, a line says where it comes from: a mailbox, for an email.
const inProject = (l: LigneHistorique) => /^\d+$/.test(l.groupe);

export function HistoriqueNotifications() {
  const requete = useHistoriqueNotifications();
  const geste = useGesteHistorique();
  const [annonce, setAnnonce] = useState("");
  const h1 = useRef<HTMLHeadingElement>(null);
  const titreNouveautes = useRef<HTMLHeadingElement>(null);
  const titrePrecedentes = useRef<HTMLHeadingElement>(null);
  const d = requete.data;

  // Un geste : la ligne change de section ou disparaît, le focus passe au titre de la
  // section d'où elle part (jamais sur BODY), et le résultat est annoncé.
  const faire = (g: GesteHistorique, retour: React.RefObject<HTMLElement | null>, dit: string, echec: string) => {
    if (geste.isPending) return;
    geste.mutate(g, {
      onSuccess: () => {
        setAnnonce(dit);
        retour.current?.focus();
      },
      onError: () => setAnnonce(echec),
    });
  };

  const groupes = new Map<string, { nom: string | null; lignes: LigneHistorique[] }>();
  for (const l of d?.nouveautes ?? []) {
    const g = groupes.get(l.groupe) ?? { nom: inProject(l) ? l.project : null, lignes: [] };
    g.lignes.push(l);
    groupes.set(l.groupe, g);
  }

  return (
    <div className="flex max-w-[960px] flex-col gap-6 pb-10">
      <Breadcrumb items={[{ libelle: "Historique des notifications" }]} />
      <header className="flex flex-col gap-2">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Historique des notifications
        </h1>
        {d && <p className="m-0 text-encre-douce">Ce qui t'a été signalé dans {d.hub.name}.</p>}
        <nav aria-label="Autres écrans de notifications" className="flex flex-wrap gap-x-4">
          <Link to="/notifications" className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}>
            Retour à « Pour toi »
          </Link>
          <Link to="/messagerie" className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}>
            Tes conversations (Messagerie)
          </Link>
          <Link to="/account/notifications" className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focus}`}>
            Activer les notifications sur cet appareil
          </Link>
        </nav>
      </header>

      <p role="status" className="sr-only">
        {annonce}
      </p>

      {echecInitial(requete) ? (
        <Echec quoi="l'historique" requete={requete} testId="historique-echec" />
      ) : !d ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : (
        <>
          <section aria-labelledby="h-nouveautes" className="flex flex-col gap-3" data-testid="historique-nouveautes">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <h2 id="h-nouveautes" ref={titreNouveautes} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
                Nouveautés pour toi
              </h2>
              {d.nouveautes.length > 0 && (
                <button
                  type="button"
                  aria-disabled={geste.isPending}
                  onClick={() => faire({ geste: "tout" }, titreNouveautes, "Tout est marqué comme lu.", "Impossible de tout marquer comme lu.")}
                  className={secondaire}
                  data-testid="historique-tout-lu"
                >
                  Tout marquer lu
                </button>
              )}
            </div>
            {d.nouveautes.length === 0 ? (
              <p className="m-0 text-encre-douce">Tu es à jour.</p>
            ) : (
              [...groupes.entries()].map(([cle, g]) => (
                <div key={cle} className={`${carte} overflow-hidden`} data-testid="historique-groupe">
                  <div className="flex flex-wrap items-center justify-between gap-2 border-b border-encre/10 bg-fond-vide px-4">
                    <div className="flex flex-wrap items-center gap-x-2">
                      <h3 className="m-0 text-sm font-black uppercase tracking-wide text-encre-douce">
                        {g.nom && /^\d+$/.test(cle) ? (
                          <a href={ouvrirProjet(Number(cle))} className={`inline-flex min-h-11 items-center text-inherit no-underline hover:underline ${focus}`}>
                            {g.nom}
                          </a>
                        ) : (
                          (g.nom ?? "Sans projet")
                        )}
                      </h3>
                      <span className="text-sm text-texte-discret" data-testid="historique-groupe-compte">
                        {g.lignes.length} notification{g.lignes.length > 1 ? "s" : ""}
                      </span>
                    </div>
                    {groupes.size > 1 && (
                      <button
                        type="button"
                        aria-disabled={geste.isPending}
                        onClick={() => faire({ geste: "tout", groupe: cle }, titreNouveautes, `Le groupe ${g.nom ?? "sans projet"} est marqué comme lu.`, "Impossible de marquer ce groupe comme lu.")}
                        className={`${bouton} text-prune underline aria-disabled:cursor-wait`}
                      >
                        Tout marquer lu<span className="sr-only"> : {g.nom ?? "sans projet"}</span>
                      </button>
                    )}
                  </div>
                  <ul className="m-0 list-none p-0">
                    {g.lignes.map((l) => (
                      <Ligne key={l.id} l={l} dansGroupe={inProject(l)}>
                        <Actions l={l} faire={faire} retour={titreNouveautes} occupe={geste.isPending} />
                      </Ligne>
                    ))}
                  </ul>
                </div>
              ))
            )}
          </section>

          <section aria-labelledby="h-precedentes" className="flex flex-col gap-3" data-testid="historique-precedentes">
            <h2 id="h-precedentes" ref={titrePrecedentes} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
              Précédentes
            </h2>
            {d.precedentes.length === 0 ? (
              <p className="m-0 text-encre-douce">Rien de plus ancien.</p>
            ) : (
              <ul className={`${carte} m-0 list-none p-0`}>
                {d.precedentes.map((l) => (
                  <Ligne key={l.id} l={l} dansGroupe={false}>
                    <Actions l={l} faire={faire} retour={titrePrecedentes} occupe={geste.isPending} />
                  </Ligne>
                ))}
              </ul>
            )}
          </section>
        </>
      )}
    </div>
  );
}

function Ligne({ l, dansGroupe, children }: { l: LigneHistorique; dansGroupe: boolean; children: ReactNode }) {
  const texte = (
    <>
      <span className={l.lue ? "" : "font-bold"}>{phraseComplete(l)}</span>
      {l.title && <> «{" "}{l.title}{" "}»</>}
      {l.complement && <> {l.complement}</>}
    </>
  );
  return (
    <li className="relative flex flex-wrap items-start gap-2 border-t border-encre/10 px-4 py-3 first:border-t-0 sm:flex-nowrap" data-testid="historique-ligne">
      <div className="min-w-0 flex-1">
        <p className={`m-0 text-[15px] leading-snug [overflow-wrap:anywhere] ${l.lue ? "text-encre-douce" : "text-encre"}`}>
          {l.recording_id || l.mail_conversation_id || l.mail_review_id ? (
            // `/ouvrir/notification/:id` marque la ligne lue puis mène à ce dont elle parle.
            <a href={ouvrirMention(l.id)} className={`inline-flex min-h-11 items-center text-inherit no-underline hover:underline ${focus}`}>
              <span>{texte}</span>
            </a>
          ) : (
            texte
          )}
        </p>
        {l.indice && (
          <p className="m-0 text-sm text-texte-discret" data-testid="historique-indice">
            {l.indice}
          </p>
        )}
        <p className="m-0 flex flex-wrap items-center gap-x-2 text-sm text-texte-discret">
          {!dansGroupe && l.project && <span className="font-bold text-encre-douce">{l.project}</span>}
          <span>{ilYa(l.created_at)}</span>
          {!l.lue && <span className="rounded-full bg-tuile-lavande px-2 text-xs font-bold text-encre">Non lue</span>}
        </p>
        {l.brief && (
          // Hors du lien de la ligne : un lien dans un lien n'est pas du HTML.
          <div className="text-sm text-texte-discret" data-testid="historique-brief">
            <p className="m-0">{l.brief.phrase}</p>
            <a href={l.brief.url} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
              Préparer l'ordre du jour
            </a>
          </div>
        )}
      </div>
      <div className="flex flex-none flex-wrap items-center gap-1">{children}</div>
    </li>
  );
}

function Actions({
  l,
  faire,
  retour,
  occupe,
}: {
  l: LigneHistorique;
  faire: (g: GesteHistorique, retour: React.RefObject<HTMLElement | null>, dit: string, echec: string) => void;
  retour: React.RefObject<HTMLElement | null>;
  occupe: boolean;
}) {
  const nom = l.title ?? phraseComplete(l);
  return (
    <>
      {l.lue ? (
        <button
          type="button"
          aria-disabled={occupe}
          onClick={() => faire({ geste: "non_lue", id: l.id }, retour, "Notification marquée comme non lue.", "Impossible de la marquer comme non lue.")}
          className={secondaire}
        >
          Marquer comme non lue<span className="sr-only"> : {nom}</span>
        </button>
      ) : (
        <button
          type="button"
          aria-disabled={occupe}
          onClick={() => faire({ geste: "lue", id: l.id }, retour, "Notification marquée comme lue.", "Impossible de la marquer comme lue.")}
          className={secondaire}
        >
          Marquer comme lue<span className="sr-only"> : {nom}</span>
        </button>
      )}
      {l.arretable && l.recording_id && (
        <button
          type="button"
          aria-disabled={occupe}
          onClick={() => faire({ geste: "arreter", recording_id: l.recording_id! }, retour, "Tu ne seras plus prévenu·e pour ce fil.", "Impossible d'arrêter les notifications de ce fil.")}
          className={`${bouton} text-encre underline aria-disabled:cursor-wait`}
        >
          Arrêter les notifications<span className="sr-only"> : {nom}</span>
        </button>
      )}
    </>
  );
}
