import { useRef } from "react";
import { Link } from "react-router";
import { useAvisBoosts, useMesBoosts, type CarteBoost } from "../api/myBoosts";
import { useAlertText, useAnnouncer } from "../lib/announce";
import { Avatar } from "../ui/Avatar";
import { carte, focus } from "./academy/CadreAcademy";
import { useFocusALArrivee } from "./projet/annonceDArrivee";

// « Mes boosts » (v2), d'après la v1 /boosts (ISC-188/189, #1040) : les boosts
// que d'autres ont donnés sur ce que j'ai créé dans ce hub, une journée puis une
// carte par élément boosté, la plus récente d'abord. Chaque carte nomme
// l'élément (type, titre, extrait) et y mène ; ses boosts s'y alignent en
// pastilles (avatar et contenu). Le réglage « toutes les 3 heures » se bascule
// d'un geste : jamais en temps réel.

export function MesBoosts() {
  const requete = useMesBoosts();
  const avis = useAvisBoosts();
  const [annonce, annoncer] = useAnnouncer();
  const [refus, setRefus, refusKey] = useAlertText();
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(requete.data ? "mes-boosts" : null, h1);
  const donnees = requete.data;

  const basculer = () => {
    if (!donnees || avis.isPending) return;
    const voulu = !donnees.notify;
    avis.mutate(voulu, {
      onSuccess: (actif) => {
        setRefus(null);
        annoncer(actif ? "Tu seras prévenu·e des nouveaux boosts toutes les 3 heures." : "Tu ne seras plus prévenu·e des nouveaux boosts.");
      },
      onError: () => {
        annoncer("");
        setRefus("Le réglage n'a pas pu être changé. Réessaie dans un instant.");
      },
    });
  };

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-5">
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
        Mes boosts
      </h1>
      <p role="status" className="m-0 text-[15px] font-bold text-ton-succes empty:sr-only" data-testid="boosts-annonce">
        {annonce}
      </p>
      {refus && (
        <p key={refusKey} role="alert" className="m-0 font-bold text-alerte">
          {refus}
        </p>
      )}

      {requete.errorUpdateCount > 0 && !donnees ? (
        <Echec enCours={requete.isFetching} essai={requete.errorUpdateCount} relire={() => requete.refetch()} />
      ) : requete.isPending || !donnees ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : (
        <>
          <button
            type="button"
            role="switch"
            aria-checked={donnees.notify}
            aria-disabled={avis.isPending}
            onClick={basculer}
            className={`inline-flex min-h-11 max-w-full items-center gap-3 self-start rounded-full px-4 py-2 text-left text-sm font-bold ring-1 ring-inset aria-disabled:opacity-60 ${
              donnees.notify ? "bg-tuile-lavande text-prune ring-prune/30" : "text-encre-douce ring-encre/15 hover:bg-survol-liste"
            } ${focus}`}
            data-testid="boosts-avis"
          >
            <span aria-hidden="true" className={`relative h-5 w-9 flex-none rounded-full transition ${donnees.notify ? "bg-encre" : "bg-piste-switch"}`}>
              <span className={`absolute top-0.5 h-4 w-4 rounded-full bg-white transition ${donnees.notify ? "left-4" : "left-0.5"}`} />
            </span>
            <span>Préviens-moi des nouveaux boosts toutes les 3 heures</span>
          </button>

          {donnees.days.length === 0 ? (
            <p className={`${carte} m-0 p-5 text-encre-douce`} data-testid="boosts-vide">
              Personne ne t'a encore boosté. Ça viendra !
            </p>
          ) : (
            donnees.days.map((jour) => (
              <section key={jour.date} aria-labelledby={`boosts-${jour.date}`} className="flex min-w-0 flex-col gap-2" data-testid="boosts-jour">
                <h2 id={`boosts-${jour.date}`} className="m-0 text-sm font-bold uppercase tracking-wide text-texte-discret">
                  {jour.label}
                </h2>
                <ul className="m-0 flex list-none flex-col gap-2 p-0">
                  {jour.cards.map((c) => (
                    <Carte key={c.key} carte={c} />
                  ))}
                </ul>
              </section>
            ))
          )}
        </>
      )}
    </div>
  );
}

function Carte({ carte: c }: { carte: CarteBoost }) {
  const titreClasse = "min-w-0 max-w-full [overflow-wrap:anywhere] font-bold text-encre";
  return (
    <li className={`${carte} flex min-w-0 flex-wrap items-start justify-between gap-x-3 gap-y-2 p-4`} data-testid="boosts-carte">
      <div className="flex min-w-0 flex-1 basis-56 flex-col gap-0.5">
        <span className="text-xs font-bold uppercase tracking-wide text-texte-discret">{c.type_label}</span>
        {c.lien === null ? (
          <>
            <span className={titreClasse}>{c.title}</span>
            <span className="text-sm text-texte-discret">Cet élément n'est plus accessible</span>
          </>
        ) : "app" in c.lien ? (
          <Link to={c.lien.app} className={`${titreClasse} inline-flex min-h-11 items-center no-underline hover:underline ${focus}`}>
            {c.title}
          </Link>
        ) : (
          <a href={c.lien.v1} className={`${titreClasse} inline-flex min-h-11 items-center no-underline hover:underline ${focus}`}>
            {c.title}
          </a>
        )}
        {c.excerpt && <span className="min-w-0 [overflow-wrap:anywhere] text-sm text-encre-douce">{c.excerpt}</span>}
      </div>
      <ul className="m-0 flex min-w-0 max-w-full list-none flex-wrap items-center gap-1.5 p-0" aria-label={`Boosts sur « ${c.title} »`}>
        {c.boosts.map((b) => (
          <li
            key={b.id}
            className="inline-flex min-w-0 max-w-full items-center gap-1.5 rounded-full bg-tuile-ble py-0.5 pl-0.5 pr-2.5 text-sm ring-1 ring-inset ring-ton-attention/20"
            data-testid="boosts-pastille"
          >
            <span aria-hidden="true" className="flex flex-none">
              <Avatar name={b.booster.name ?? "?"} size={22} />
            </span>
            <span className="sr-only">{b.booster.name} :</span>
            <span className="min-w-0 [overflow-wrap:anywhere]">{b.content}</span>
          </li>
        ))}
      </ul>
    </li>
  );
}

// L'échec reste monté pendant le nouvel essai : on le choisit sur
// errorUpdateCount, qui survit au relancement (TanStack v5 remet le statut à
// « pending » quand une requête sans données repart). Le bouton garde le focus
// (aria-disabled plutôt que disabled) ; un nouvel échec redit l'alerte. Seul
// le texte est l'alerte : le bouton n'y est pas lu deux fois.
function Echec({ relire, enCours, essai }: { relire: () => Promise<unknown>; enCours: boolean; essai: number }) {
  const bouton = useRef<HTMLButtonElement>(null);
  const relancer = () => {
    if (enCours) return;
    void relire().then(() => bouton.current?.focus());
  };
  return (
    <div className="flex flex-wrap items-center gap-3" data-testid="boosts-echec">
      <p key={essai} role="alert" className="m-0">
        Impossible de charger tes boosts.
      </p>
      <button
        ref={bouton}
        type="button"
        onClick={relancer}
        aria-disabled={enCours}
        className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 font-bold text-white aria-disabled:opacity-60 ${focus}`}
      >
        {enCours ? "Nouvel essai…" : "Réessayer"}
      </button>
    </div>
  );
}
