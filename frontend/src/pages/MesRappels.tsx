import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../api/client";
import { envoyerFichier } from "../api/envoiDirect";
import { useCocherRappel, useModifierRappel, useRappel, useSupprimerRappel, type Rappel, type RappelDetaille } from "../api/myTasks";
import { ecartEnJours, echeance } from "../lib/dates";
import { ouvrirMessageGarde } from "../lib/v1";
import { Button, classesBouton } from "../ui/Button";
import { CLASSES_CHAMP } from "../ui/Champs";
import { ModaleConfirmation } from "../ui/ModaleConfirmation";
import { Tiroir } from "../ui/Tiroir";
import { corpsVide } from "./messagerie/riche";
import { EditeurDocument, type EditeurHandle } from "./messagerie/EditeurRiche";
import { GestesDeLigne } from "./MesTachesGestes";

// Les rappels de « Mes tâches » (Weekly Academy, 2026-12-16) : « on ne peut pas
// les ouvrir ni leur ajouter un détail », « presque comme des post-it ».
//   • En haut de « Ma journée » et de « Toutes », une rangée de post-it : le titre,
//     le début des détails, l'échéance ; la case les coche, un clic les ouvre.
//   • Ouvert, un rappel est un tiroir : titre, échéance et détails (éditeur riche,
//     fichiers compris), puis ses gestes : fait, ranger dans un projet, supprimer.

// Au-delà, la rangée se replie : les tâches restent visibles sans défiler.
const VISIBLES = 6;

export function PostItsDeRappels({
  rappels,
  date,
  nomDuHub,
  onOuvrir,
  onNouveau,
  annoncer,
}: {
  rappels: Rappel[];
  date: string;
  nomDuHub: (id: number | null) => string | null;
  onOuvrir: (r: Rappel) => void;
  onNouveau: () => void;
  annoncer: (m: string) => void;
}) {
  const [tous, setTous] = useState(false);
  const montres = tous ? rappels : rappels.slice(0, VISIBLES);
  const caches = rappels.length - montres.length;

  return (
    <section aria-label="Mes rappels" className="flex flex-col gap-3" data-testid="post-its">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <h2 className="m-0 flex items-baseline gap-2 text-h2 font-black leading-normal text-encre">
          Mes rappels
          {rappels.length > 0 && <span className="text-courant font-semibold text-texte-discret tabular-nums">{rappels.length}</span>}
        </h2>
        <button
          type="button"
          onClick={onNouveau}
          className="ml-auto inline-flex min-h-11 items-center gap-1.5 rounded-lg border-[1.5px] border-dashed border-prune/45 bg-transparent px-3.5 text-sm font-semibold text-prune hover:border-prune hover:bg-prune/5 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
          data-testid="post-it-nouveau"
        >
          <svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
            <path d="M12 5v14M5 12h14" />
          </svg>
          Nouveau rappel
        </button>
      </div>
      {rappels.length === 0 ? (
        <p className="m-0 rounded-xl bg-planche px-5 py-4 text-sm text-encre-douce">Ce que tu ne veux pas oublier, rien que pour toi.</p>
      ) : (
        // Une planche de pense-bêtes carrés ; sur téléphone, ils défilent de côté
        // et les tâches restent à portée de pouce.
        <ul
          className="m-0 flex list-none snap-x snap-mandatory gap-3.5 overflow-x-auto rounded-xl bg-planche p-4 sm:grid sm:snap-none sm:grid-cols-[repeat(auto-fill,minmax(11rem,1fr))] sm:gap-5 sm:overflow-visible sm:p-5 lg:grid-cols-[repeat(auto-fill,minmax(11rem,13rem))]"
          data-testid="post-its-liste"
        >
          {montres.map((r) => (
            <PostIt key={r.id} r={r} date={date} hub={nomDuHub(r.hub_id)} onOuvrir={() => onOuvrir(r)} annoncer={annoncer} />
          ))}
        </ul>
      )}
      {(caches > 0 || tous) && rappels.length > VISIBLES && (
        <button type="button" onClick={() => setTous((x) => !x)} className="min-h-11 self-start text-sm font-bold text-prune hover:underline" data-testid="post-its-tous">
          {tous ? "Replier mes rappels" : `Voir mes ${caches} autres rappels`}
        </button>
      )}
    </section>
  );
}

// Tous sur le jaune canari des vrais Post-it (Michael, 2026-12-16) ; le retard
// se lit sur la date, en rouge.
const CALENDRIER = (
  <svg aria-hidden="true" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" className="flex-none">
    <rect x="3" y="4" width="18" height="18" rx="2" />
    <path d="M16 2v4M8 2v4M3 10h18" />
  </svg>
);

function PostIt({ r, date, hub, onOuvrir, annoncer }: { r: Rappel; date: string; hub: string | null; onOuvrir: () => void; annoncer: (m: string) => void }) {
  const cocher = useCocherRappel();
  const ecart = r.due_on && date ? ecartEnJours(r.due_on, date) : null;
  const enRetard = ecart !== null && ecart < 0;
  const coche = cocher.isPending || cocher.isSuccess;

  return (
    <li
      className={`group relative flex aspect-square w-40 flex-none snap-start flex-col gap-2 rounded-[2px] px-3.5 pb-3 pt-[1.875rem] shadow-pense-bete transition-[opacity,box-shadow,transform] before:absolute before:inset-x-0 before:top-0 before:h-[1.125rem] before:bg-black/5 before:content-[''] hover:-translate-y-0.5 hover:shadow-pense-bete-leve sm:w-auto bg-post-it ${coche ? "opacity-60" : ""}`}
      data-testid="post-it"
    >
      <div className="flex items-start gap-2.5">
        <button
          type="button"
          data-cocher
          onClick={() => {
            if (cocher.isPending) return;
            cocher.mutate({ id: r.id, hubId: r.hub_id, fait: true }, { onSuccess: () => annoncer(`« ${r.title} » est fait.`) });
          }}
          aria-label={`Marquer « ${r.title} » comme fait`}
          className="relative z-10 -m-2.5 flex h-11 w-11 flex-none items-center justify-center"
        >
          <span aria-hidden="true" className={`h-5 w-5 rounded-md border-2 ${coche ? "border-prune bg-prune" : "border-encre/45 bg-white/70"}`} />
        </button>
        <button
          type="button"
          onClick={onOuvrir}
          className={`min-w-0 flex-1 text-left text-[0.9375rem] font-semibold leading-snug sm:text-base text-encre [overflow-wrap:anywhere] after:absolute after:inset-0 after:rounded-[2px] after:content-[''] group-hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-offset-2 focus-visible:after:outline-prune ${coche ? "line-through" : ""}`}
          data-testid="post-it-titre"
        >
          {r.title}
        </button>
      </div>
      {r.notes_excerpt && (
        <p className="m-0 line-clamp-2 text-sm leading-snug text-encre/75 [overflow-wrap:anywhere]" data-testid="post-it-details">
          {r.notes_excerpt}
        </p>
      )}
      {cocher.isError && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          Ça n'a pas marché. Réessaie.
        </p>
      )}
      {(r.due_on || hub || r.saved_message_id) && (
        <p className="m-0 mt-auto flex flex-wrap items-center gap-x-2 gap-y-1 text-sm">
          {r.due_on && date && (
            <span className={`inline-flex items-center gap-1.5 font-semibold ${enRetard ? "text-alerte" : "text-encre"}`}>
              {CALENDRIER}
              {enRetard && <span className="sr-only">En retard : </span>}
              {echeance(r.due_on, date)}
            </span>
          )}
          {r.saved_message_id && (
            <a href={ouvrirMessageGarde(r.saved_message_id)} className="relative z-10 inline-flex min-h-11 items-center font-bold text-prune hover:underline" data-testid="my-reminder-message">
              Voir le message
            </a>
          )}
          {hub && <span className="rounded-full bg-white/60 px-2 py-px text-pastille font-bold text-encre-douce">{hub}</span>}
        </p>
      )}
    </li>
  );
}

// Le tiroir d'un rappel. Tout s'enregistre d'un coup (« Enregistrer ») ; fermer
// avec des changements demande d'abord s'il faut les laisser.
export function PanneauRappel({ rappel, onFermer, annoncer }: { rappel: Rappel; onFermer: () => void; annoncer: (m: string) => void }) {
  const titreId = useId();
  const page = useRappel(rappel.id, rappel.hub_id);
  const [quitter, setQuitter] = useState(false);
  const sale = useRef(false);
  const fermer = () => (sale.current ? setQuitter(true) : onFermer());

  return (
    <Tiroir titreId={titreId} onFermer={fermer}>
      <article className="flex min-h-full flex-col gap-5 p-6" data-testid="panneau-rappel">
        <header className="flex items-center gap-3">
          <div className="flex min-w-0 flex-1 flex-col gap-2">
            <span className="self-start rounded-full bg-tuile-ble px-2.5 py-0.5 text-xs font-bold text-ton-attention">Rappel</span>
            {/* Le titre se modifie dans le champ juste dessous : le nom du tiroir reste pour les lecteurs d'écran. */}
            <h2 id={titreId} className="sr-only">
              {page.data?.title ?? rappel.title}
            </h2>
          </div>
          <button type="button" onClick={fermer} className={`${classesBouton("secondary")} max-md:h-11`} data-testid="panneau-fermer">
            Fermer
          </button>
        </header>
        {page.isPending ? (
          <p role="status" className="m-0 text-texte-discret">
            Chargement du rappel…
          </p>
        ) : page.isError ? (
          <p role="alert" className="m-0 text-encre">
            Ce rappel est introuvable. Il a peut-être été supprimé ou rangé dans un projet.
          </p>
        ) : (
          <Formulaire r={page.data} hubId={rappel.hub_id} annoncer={annoncer} onFermer={onFermer} onSale={(x) => (sale.current = x)} />
        )}
      </article>
      {quitter && (
        <ModaleConfirmation
          titre="Fermer sans enregistrer ?"
          libelle="Fermer sans enregistrer"
          onConfirmer={() => {
            setQuitter(false);
            onFermer();
          }}
          onAnnuler={() => setQuitter(false)}
          testId="rappel-quitter"
        >
          Tes changements sur ce rappel seront perdus.
        </ModaleConfirmation>
      )}
    </Tiroir>
  );
}

function Formulaire({
  r,
  hubId,
  annoncer,
  onFermer,
  onSale,
}: {
  r: RappelDetaille;
  hubId: number;
  annoncer: (m: string) => void;
  onFermer: () => void;
  onSale: (sale: boolean) => void;
}) {
  const base = useId();
  const modifier = useModifierRappel();
  const supprimer = useSupprimerRappel();
  const cocher = useCocherRappel();
  const editeur = useRef<EditeurHandle>(null);
  const [titre, setTitre] = useState(r.title);
  const [due, setDue] = useState(r.due_on ?? "");
  const [notesTouchees, setNotesTouchees] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const [confirmer, setConfirmer] = useState(false);
  const [ranger, setRanger] = useState(false);
  const [enregistre, setEnregistre] = useState(false);

  const sale = titre !== r.title || due !== (r.due_on ?? "") || notesTouchees;
  useEffect(() => {
    onSale(sale);
    if (sale) setEnregistre(false);
  }, [sale, onSale]);

  const refuser = (m: string) => {
    setErreur(m);
    setNErreur((n) => n + 1);
  };

  const enregistrer = (e: FormEvent) => {
    e.preventDefault();
    if (modifier.isPending) return;
    if (!titre.trim()) return refuser("Le rappel a besoin d'un titre.");
    if (editeur.current?.enCours()) return refuser("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    setErreur(null);
    const html = editeur.current?.html() ?? "";
    modifier.mutate(
      { id: r.id, hubId, title: titre.trim(), due_on: due || null, ...(notesTouchees ? { notes: corpsVide(html) ? "" : html } : {}) },
      {
        onSuccess: (neuf) => {
          setTitre(neuf?.title ?? titre.trim());
          setNotesTouchees(false);
          setEnregistre(true);
          annoncer("Rappel enregistré.");
        },
        onError: (x) => refuser(x instanceof ApiError && x.status === 422 ? "Un fichier joint n'a pas pu être gardé. Retire-le et réessaie." : "Le rappel n'a pas été enregistré. Réessaie dans un instant."),
      },
    );
  };

  return (
    <>
      <form noValidate onSubmit={enregistrer} className="flex flex-col gap-4" aria-label="Modifier le rappel">
        <div className="-mx-3 -mt-2 flex flex-col">
          <label htmlFor={`${base}-titre`} className="sr-only">
            Titre
          </label>
          <textarea
            id={`${base}-titre`}
            value={titre}
            rows={1}
            maxLength={500}
            onChange={(e) => setTitre(e.target.value.replace(/\n/g, " "))}
            onKeyDown={(e) => {
              if (e.key === "Enter") e.preventDefault();
            }}
            className="min-h-11 [field-sizing:content] resize-none rounded-lg border border-transparent bg-transparent px-3 py-1.5 text-h2 font-black leading-snug text-encre [overflow-wrap:anywhere] hover:border-encre/15 focus-visible:border-filet-champ focus-visible:bg-white focus-visible:outline-2 focus-visible:outline-prune aria-[invalid=true]:border-alerte"
            aria-invalid={erreur && !titre.trim() ? true : undefined}
            data-testid="rappel-titre"
          />
        </div>
        <div className="flex flex-col gap-1 sm:max-w-xs">
          <label htmlFor={`${base}-due`} className="text-sm font-bold text-encre-douce">
            Échéance (facultative)
          </label>
          <input id={`${base}-due`} type="date" value={due} onChange={(e) => setDue(e.target.value)} className={CLASSES_CHAMP} data-testid="rappel-echeance" />
        </div>
        <div className="flex flex-col gap-1">
          <span id={`${base}-details`} className="text-sm font-bold text-encre-douce">
            Détails
          </span>
          <EditeurDocument
            ref={editeur}
            id={`${base}-notes`}
            label="Détails du rappel"
            labelledBy={`${base}-details`}
            placeholder="Ajouter des détails, un lien, un fichier…"
            initial={r.notes_source_html ?? ""}
            onChange={() => setNotesTouchees(true)}
            televerser={(f) => envoyerFichier(f, { hubId })}
          />
        </div>
        {erreur && (
          <p key={nErreur} role="alert" className="m-0 text-sm font-semibold text-alerte">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <Button type="submit" variant="primary" aria-disabled={modifier.isPending || undefined} data-testid="rappel-enregistrer">
            {modifier.isPending ? "Enregistrement…" : "Enregistrer"}
          </Button>
          {enregistre && !sale && (
            <p role="status" className="m-0 text-sm font-semibold text-ton-succes">
              Enregistré
            </p>
          )}
        </div>
      </form>

      <footer className="mt-auto flex flex-col gap-3 border-t border-encre/10 pt-4">
        {ranger ? (
          <GestesDeLigne
            id={`${base}-ranger`}
            cible={{ kind: "rappel", id: r.id, hubId, titre: r.title }}
            annoncer={annoncer}
            apresDisparition={onFermer}
            rendreFocus={() => setRanger(false)}
            directDeplacer
          />
        ) : (
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={cocher.isPending || undefined}
              onClick={() => {
                if (cocher.isPending) return;
                cocher.mutate(
                  { id: r.id, hubId, fait: !r.completed },
                  {
                    onSuccess: () => {
                      annoncer(r.completed ? `« ${r.title} » est rouvert.` : `« ${r.title} » est fait.`);
                      onFermer();
                    },
                  },
                );
              }}
              className={classesBouton("secondary")}
              data-testid="rappel-fait"
            >
              {r.completed ? "Rouvrir" : "Marquer comme fait"}
            </button>
            {!r.completed && (
              <button type="button" onClick={() => setRanger(true)} className={classesBouton("secondary")} data-testid="rappel-ranger">
                Ranger dans un projet
              </button>
            )}
            <button type="button" onClick={() => setConfirmer(true)} className={`${classesBouton("danger")} sm:ml-auto`} data-testid="rappel-supprimer">
              Supprimer
            </button>
          </div>
        )}
        {r.saved_message_id && (
          <a href={ouvrirMessageGarde(r.saved_message_id)} className="self-start text-sm font-bold text-prune hover:underline">
            Voir le message d'origine
          </a>
        )}
        {(cocher.isError || supprimer.isError) && (
          <p role="alert" className="m-0 text-sm font-semibold text-alerte">
            Ça n'a pas marché. Réessaie dans un instant.
          </p>
        )}
      </footer>

      {confirmer && (
        <ModaleConfirmation
          titre="Supprimer ce rappel ?"
          libelle="Supprimer"
          danger
          envoi={supprimer.isPending}
          onConfirmer={() =>
            supprimer.mutate(
              { id: r.id, hubId },
              {
                onSuccess: () => {
                  setConfirmer(false);
                  annoncer(`« ${r.title} » est supprimé.`);
                  onFermer();
                },
                onError: () => setConfirmer(false),
              },
            )
          }
          onAnnuler={() => setConfirmer(false)}
          testId="rappel-supprimer-confirmation"
        >
          « {r.title} » et ses détails disparaîtront. Ça ne se défait pas.
        </ModaleConfirmation>
      )}
    </>
  );
}
