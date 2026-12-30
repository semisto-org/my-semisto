import { useEffect, useId, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { useGesteSeance, useSeance, type GesteSeance, type PageSeance, type Portee } from "../../api/academySeance";
import { ApiError } from "../../api/client";
import { assainir } from "../messagerie/riche";
import { EditeurDocument } from "../messagerie/EditeurRiche";
import { EnteteSession, Lien } from "./EnteteSession";
import { FilSession } from "./Presences";
import { ChoixPersonnes } from "./Reglages";
import { notesEditables } from "./TypeFiche";

// Ajouter ou modifier une séance d'une session, d'après le composer v1
// (`schedule_entries/_form`) sur un projet Academy : titre, début, fin, journée
// entière, sur plusieurs jours, la logistique (point de rendez-vous,
// hébergement, repas, à emporter, animateurs) et, sur une série, la portée de
// la modification. La répétition, le mode et le type de réunion, les
// organisateurs et les participants restent dans le composer de l'agenda
// (`/events/:id/edit`, « Plus d'options »). Une séance existante s'annule (avec un motif), se rétablit et
// se supprime, comme depuis le ··· de la fiche v1.
// Rien ne s'enregistre au changement d'un champ : « Enregistrer » le fait.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const principal = `${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaire = `${bouton} border border-encre/20 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-70`;
const danger = `${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:cursor-wait aria-disabled:opacity-70`;
const lien = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
const carte = "rounded-[22px] bg-white p-4 shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)] sm:p-6";
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`;
const etiquette = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre";
const aide = "m-0 text-sm font-normal text-texte-discret";
const titreSection = "m-0 text-[19px] font-black text-encre";

export const ANNONCES = { ajoutee: "Séance ajoutée.", modifiee: "Séance mise à jour.", supprimee: "Séance supprimée." } as const;

export function messageSeance(e: unknown): string {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu ne fais que lire cette session : ses séances ne se changent pas d'ici.";
    if (e.code === "meeting_state") {
      const raison = (e.details as { error?: { reason?: string } }).error?.reason;
      return raison ? `Impossible : ${raison}.` : "La séance a changé d'état entre-temps. Recharge la page.";
    }
    if (e.code === "organizers_only") return "Seul·e un·e organisateur·rice de la séance peut faire ça.";
    if (e.code === "invalid") {
      const messages = (e.details as { error?: { messages?: string[] } }).error?.messages ?? [];
      return messages.length ? `Pas enregistré : ${messages.join(", ")}.` : "Pas enregistré : un champ n'est pas valide.";
    }
    if (e.status === 404) return "Cette séance est introuvable, ou tu n'y as pas accès.";
  }
  return "Ça n'a pas marché. Réessaie dans un instant.";
}

export function Seance() {
  const { id, seanceId } = useParams();
  const page = useSeance(id, seanceId);
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);
  const nouvelle = seanceId === undefined;
  const titrePage = nouvelle ? "Nouvelle séance" : "Modifier la séance";

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <FilSession id={id} nom={page.data?.entete.session.nom} page={titrePage} parent={{ libelle: "Vue d'ensemble", vers: `/academy/sessions/${id}/overview` }} />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la séance…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger la séance.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">
            Cette séance est introuvable, ou tu n'y as pas accès.{" "}
            <Link to={`/academy/sessions/${id}/overview`} className={lien}>
              Revenir à l'aperçu
            </Link>
          </p>
        )
      ) : (
        <>
          <EnteteSession entete={page.data.entete} actif="overview" />
          {/* La clé remet le formulaire à zéro quand on passe d'une séance à l'autre. */}
          <Contenu key={`${page.data.id ?? "new"}`} page={page.data} titrePage={titrePage} />
        </>
      )}
    </div>
  );
}

// ── Les dates : chaînes locales (AAAA-MM-JJ, HH:MM), comme les champs v1 ─────

const minutes = (date: string, heure: string) => {
  const [a = 0, m = 1, j = 1] = date.split("-").map(Number);
  const [h = 0, mi = 0] = (heure || "00:00").split(":").map(Number);
  return Date.UTC(a, m - 1, j, h, mi) / 60000;
};
const versChamps = (total: number) => {
  const d = new Date(total * 60000);
  const p = (n: number) => String(n).padStart(2, "0");
  return { date: `${d.getUTCFullYear()}-${p(d.getUTCMonth() + 1)}-${p(d.getUTCDate())}`, heure: `${p(d.getUTCHours())}:${p(d.getUTCMinutes())}` };
};
const dateValide = (s: string) => /^\d{4}-\d{2}-\d{2}$/.test(s);
const heureValide = (s: string) => /^\d{2}:\d{2}$/.test(s);

function Contenu({ page, titrePage }: { page: PageSeance; titrePage: string }) {
  const [annonce, setAnnonce] = useState("");
  const minuteur = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(minuteur.current), []);
  // Vider puis remplir : la même phrase deux fois de suite se redit.
  const annoncer = (m: string) => {
    setAnnonce("");
    clearTimeout(minuteur.current);
    minuteur.current = setTimeout(() => setAnnonce(m), 50);
  };

  return (
    <div className="flex flex-col gap-6">
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <h2 className="m-0 text-[clamp(1.4rem,4vw,1.75rem)] font-black text-encre">{titrePage}</h2>
      {page.annulation?.annulee && (
        <div className="rounded-xl bg-tuile-rose px-4 py-3 text-sm text-ton-erreur ring-1 ring-inset ring-alerte/30" data-testid="seance-annulee">
          <p className="m-0 font-bold">Cette séance est annulée.</p>
          {page.annulation.motif && <p className="m-0 mt-1 [overflow-wrap:anywhere]">Motif : {page.annulation.motif}</p>}
        </div>
      )}
      {page.lecture ? (
        <p className="m-0 text-encre-douce">
          Tu ne fais que lire cette session : ses séances ne se changent pas d'ici.{" "}
          {page.liens.fiche && (
            <Lien url={page.liens.fiche} className={lien}>
              Voir la séance dans le Calendrier
            </Lien>
          )}
        </p>
      ) : (
        <>
          <Formulaire page={page} />
          {page.id !== null && <Gestes page={page} id={page.id} annoncer={annoncer} />}
        </>
      )}
    </div>
  );
}

// ── Le formulaire ───────────────────────────────────────────────────────────

function Formulaire({ page }: { page: PageSeance }) {
  const c = page.champs;
  const navigate = useNavigate();
  const geste = useGesteSeance();
  const ident = useId();
  const [titre, setTitre] = useState(c.titre);
  const [debutDate, setDebutDate] = useState(c.debut_date ?? "");
  const [debutHeure, setDebutHeure] = useState(c.debut_heure ?? "");
  const [finDate, setFinDate] = useState(c.fin_date ?? "");
  const [finHeure, setFinHeure] = useState(c.fin_heure ?? "");
  const [journee, setJournee] = useState(c.journee);
  // Comme en v1 : la date de fin se cache tant que la séance tient sur une journée.
  const [plusieursJours, setPlusieursJours] = useState(!!c.fin_date && c.fin_date !== c.debut_date);
  const [pointRdv, setPointRdv] = useState(c.point_rdv);
  const [aEmporter, setAEmporter] = useState(c.a_emporter);
  const [animateurs, setAnimateurs] = useState(c.animateurs);
  const deroule = useRef(c.deroule);
  const hebergement = useRef(c.hebergement);
  const repas = useRef(c.repas);
  // Le serveur dit si l'éditeur sait relire le texte (vidéos, cadres intégrés et pièces jointes sont gardés intacts) ;
  // sans son avis, l'écran en juge d'après le texte.
  const derouleEditable = useMemo(() => c.deroule_editable ?? notesEditables(c.deroule), [c.deroule, c.deroule_editable]);
  const hebergementEditable = useMemo(() => c.hebergement_editable ?? notesEditables(c.hebergement), [c.hebergement, c.hebergement_editable]);
  const repasEditable = useMemo(() => c.repas_editable ?? notesEditables(c.repas), [c.repas, c.repas_editable]);
  const plusOptions = page.liens.plus_options;
  const [portee, setPortee] = useState<Portee>(page.regle ? "all" : "this");
  const [erreurs, setErreurs] = useState<{ titre?: string; debut?: string }>({});
  const [refus, setRefus] = useState<string | null>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const champDebut = useRef<HTMLInputElement>(null);
  const champFinDate = useRef<HTMLInputElement>(null);
  const zoneRefus = useRef<HTMLParagraphElement>(null);
  // Le refus rendu, il prend le focus : l'effet passe après le rendu.
  useEffect(() => {
    if (refus) zoneRefus.current?.focus();
  }, [refus]);

  // La fin suit le début en gardant la durée (v1 `schedule_form_controller#syncEnd`).
  // La durée se mesure depuis le dernier début VALABLE : un champ vidé puis
  // retapé déplace encore la fin.
  const dernierDebut = useRef({ date: c.debut_date ?? "", heure: c.debut_heure ?? "" });
  const deplacerDebut = (date: string, heure: string) => {
    const base = dernierDebut.current;
    if (dateValide(base.date) && dateValide(date) && dateValide(finDate)) {
      const duree = minutes(finDate, finHeure) - minutes(base.date, base.heure);
      if (duree >= 0) {
        const fin = versChamps(minutes(date, heure) + duree);
        setFinDate(fin.date);
        if (heureValide(finHeure) || heureValide(heure)) setFinHeure(fin.heure);
      }
    }
    if (dateValide(date)) dernierDebut.current = { date, heure };
    setDebutDate(date);
    setDebutHeure(heure);
  };

  const champs = () => {
    const fin = plusieursJours && dateValide(finDate) ? finDate : debutDate;
    const starts_at = journee ? debutDate : `${debutDate}T${heureValide(debutHeure) ? debutHeure : "00:00"}`;
    const ends_at = journee ? fin : heureValide(finHeure) ? `${fin}T${finHeure}` : "";
    return {
      title: titre.trim(),
      starts_at,
      ends_at,
      all_day: journee,
      meeting_point: pointRdv,
      packing_list: aEmporter,
      facilitator_ids: animateurs,
      ...(derouleEditable ? { day_program: deroule.current } : {}),
      ...(hebergementEditable ? { accommodation_info: hebergement.current } : {}),
      ...(repasEditable ? { meals_info: repas.current } : {}),
    };
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (geste.isPending) return;
    const manque: { titre?: string; debut?: string } = {};
    if (!titre.trim()) manque.titre = "Donne un titre à la séance.";
    if (!dateValide(debutDate)) manque.debut = "Choisis la date de la séance.";
    setErreurs(manque);
    setRefus(null);
    if (manque.titre) return champTitre.current?.focus();
    if (manque.debut) return champDebut.current?.focus();

    const g: GesteSeance =
      page.id === null
        ? { geste: "ajouter", calendrier: page.calendrier_id, champs: champs() }
        : { geste: "modifier", id: page.id, champs: champs(), ...(page.serie ? { portee } : {}) };
    geste.mutate(g, {
      onSuccess: () => navigate(page.retour.replace(/^\/app/, ""), { state: { annonce: page.id === null ? ANNONCES.ajoutee : ANNONCES.modifiee } }),
      onError: (err) => setRefus(messageSeance(err)),
    });
  };

  const occupe = geste.isPending;

  return (
    <form onSubmit={envoyer} noValidate className={`${carte} flex flex-col gap-5`} aria-label={page.id === null ? "Nouvelle séance" : "Modifier la séance"}>
      <div className={etiquette}>
        <label htmlFor={`${ident}-titre-champ`}>Titre</label>
        <input
          id={`${ident}-titre-champ`}
          ref={champTitre}
          value={titre}
          onChange={(e) => {
            setTitre(e.target.value);
            setErreurs((x) => ({ ...x, titre: undefined }));
          }}
          required
          autoComplete="off"
          placeholder="Titre de la séance"
          aria-invalid={erreurs.titre ? true : undefined}
          aria-describedby={erreurs.titre ? `${ident}-titre` : undefined}
          className={`${champ} text-lg`}
        />
        {erreurs.titre && (
          <span id={`${ident}-titre`} className="font-semibold text-alerte">
            {erreurs.titre}
          </span>
        )}
      </div>

      <fieldset className="m-0 flex min-w-0 flex-col gap-3 border-0 p-0">
        <legend className="mb-1 p-0 text-sm font-bold text-encre">Quand</legend>
        <div className="grid grid-cols-1 gap-3 min-[400px]:grid-cols-2">
          <div className={etiquette}>
            <label htmlFor={`${ident}-debut-champ`}>Début</label>
            <input
              id={`${ident}-debut-champ`}
              ref={champDebut}
              type="date"
              value={debutDate}
              onChange={(e) => deplacerDebut(e.target.value, debutHeure)}
              required
              aria-invalid={erreurs.debut ? true : undefined}
              aria-describedby={erreurs.debut ? `${ident}-debut` : undefined}
              className={champ}
            />
            {erreurs.debut && (
              <span id={`${ident}-debut`} className="font-semibold text-alerte">
                {erreurs.debut}
              </span>
            )}
          </div>
          {!journee && (
            <label className={etiquette}>
              Heure de début
              <input type="time" value={debutHeure} onChange={(e) => deplacerDebut(debutDate, e.target.value)} className={champ} />
            </label>
          )}
          {plusieursJours && (
            <label className={etiquette}>
              Fin
              <input ref={champFinDate} type="date" value={finDate} min={debutDate || undefined} onChange={(e) => setFinDate(e.target.value)} className={champ} />
            </label>
          )}
          {!journee && (
            <label className={etiquette}>
              Heure de fin
              <input type="time" value={finHeure} onChange={(e) => setFinHeure(e.target.value)} className={champ} />
            </label>
          )}
        </div>
        <div className="flex flex-wrap items-center gap-x-5 gap-y-1">
          <label className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
            <input type="checkbox" checked={journee} onChange={(e) => setJournee(e.target.checked)} className="h-5 w-5 accent-prune" />
            Toute la journée
          </label>
          {!plusieursJours && (
            <button
              type="button"
              onClick={() => {
                if (!dateValide(finDate)) setFinDate(debutDate);
                setPlusieursJours(true);
                requestAnimationFrame(() => champFinDate.current?.focus());
              }}
              className={`inline-flex min-h-11 items-center text-[15px] text-prune underline ${focus}`}
            >
              + Sur plusieurs jours
            </button>
          )}
        </div>
      </fieldset>

      <fieldset className="m-0 flex min-w-0 flex-col gap-4 rounded-xl border border-encre/10 p-3 sm:p-4">
        <legend className="px-1 text-sm font-bold text-encre">Logistique (facultatif)</legend>
        <label className={etiquette}>
          Point de rendez-vous
          <input value={pointRdv} onChange={(e) => setPointRdv(e.target.value)} placeholder="ex. 8h30 au parking de la ferme" className={champ} />
        </label>
        <Riche
          id={`${ident}-deroule`}
          libelle="Déroulé de la journée"
          aideTexte="Heure par heure : accueil, ateliers, pauses, repas, clôture. Les participant·es le retrouvent sur leur page d'activité."
          initial={c.deroule}
          editable={derouleEditable}
          onChange={(h) => (deroule.current = h)}
        />
        <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
          <Riche id={`${ident}-hebergement`} libelle="Hébergement" initial={c.hebergement} editable={hebergementEditable} onChange={(h) => (hebergement.current = h)} />
          <Riche id={`${ident}-repas`} libelle="Repas" initial={c.repas} editable={repasEditable} onChange={(h) => (repas.current = h)} />
        </div>
        <div className={etiquette}>
          <label htmlFor={`${ident}-a-emporter`}>À emporter</label>
          <textarea
            id={`${ident}-a-emporter`}
            value={aEmporter}
            onChange={(e) => setAEmporter(e.target.value)}
            rows={3}
            placeholder="Une entrée par ligne"
            aria-describedby={`${ident}-emporter`}
            className={`${champ} py-2`}
          />
          <span id={`${ident}-emporter`} className={aide}>
            Une entrée par ligne.
          </span>
        </div>
        <ChoixPersonnes
          titre="Animateurs"
          aideTexte="Les contacts du Réseau Academy qui animent cette séance."
          proposables={page.animateurs_proposables}
          choisis={animateurs}
          onChange={setAnimateurs}
        />
      </fieldset>

      {page.id !== null && page.serie && (
        <fieldset className="m-0 flex min-w-0 flex-col gap-1 rounded-xl border border-prune/20 bg-tuile-lavande/50 p-3">
          <legend className="px-1 text-sm font-bold text-encre">Appliquer la modification à</legend>
          {(
            [
              ["this", "Cet événement"],
              ["following", "Cet événement et les suivants"],
              ["all", "Toute la série"],
            ] as [Portee, string][]
          ).map(([valeur, libelle]) => (
            <label key={valeur} className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
              <input type="radio" name={`${ident}-portee`} value={valeur} checked={portee === valeur} onChange={() => setPortee(valeur)} className="h-5 w-5 accent-prune" />
              {libelle}
            </label>
          ))}
        </fieldset>
      )}

      {refus && (
        <p ref={zoneRefus} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-alerte outline-none">
          {refus}
        </p>
      )}

      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={occupe || undefined} className={principal}>
          {occupe ? "Enregistrement…" : page.id === null ? "Ajouter la séance" : "Enregistrer"}
        </button>
        <Link to={page.retour.replace(/^\/app/, "")} className={secondaire}>
          Annuler
        </Link>
        <Lien url={plusOptions} className={`${lien} sm:ml-auto`}>
          Plus d'options{" "}
          <span className="sr-only">: répétition, réunion, organisateurs et participants, dans le Calendrier</span>
        </Lien>
      </div>
    </form>
  );
}

// Hébergement / repas: same document chrome as meeting notes. Unreadable rich
// content stays read-only here; events still point to the calendar (`plusOptions`).
export function Riche({
  id,
  libelle,
  initial,
  editable,
  plusOptions,
  aideTexte,
  onChange,
}: {
  id: string;
  libelle: string;
  initial: string;
  editable: boolean;
  // Un texte non relisible se modifie là, s'il y a un lieu où le faire (l'écran d'un événement).
  plusOptions?: string;
  // Une phrase d'aide sous le libellé (ex. ce que le déroulé contient).
  aideTexte?: string;
  onChange: (html: string) => void;
}) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <span id={`${id}-libelle`} className="text-sm font-bold text-encre">
        {libelle}
      </span>
      {aideTexte && <p className={aide}>{aideTexte}</p>}
      {editable ? (
        <EditeurDocument id={id} label={libelle} labelledBy={`${id}-libelle`} initial={initial} onChange={onChange} />
      ) : (
        <>
          <div
            role="group"
            aria-labelledby={`${id}-libelle`}
            className="break-words rounded-lg border border-encre/10 bg-fond-vide/60 px-3 py-2 text-[15px] text-encre"
            dangerouslySetInnerHTML={{ __html: assainir(initial) }}
          />
          {plusOptions ? (
            <p className={aide}>
              Ce texte porte des pièces jointes, des images ou des tableaux que cet écran ne sait pas encore garder.{" "}
              <Lien url={plusOptions} className={lien}>
                Le modifier dans le Calendrier
              </Lien>
            </p>
          ) : (
            <p className={aide}>Ce texte porte un élément que cet écran ne sait pas garder : il reste tel quel.</p>
          )}
        </>
      )}
    </div>
  );
}

// ── Annuler, rétablir, supprimer ────────────────────────────────────────────

type Panneau = null | "annuler" | "retablir" | "supprimer";

function Gestes({ page, id, annoncer }: { page: PageSeance; id: number; annoncer: (m: string) => void }) {
  const navigate = useNavigate();
  const geste = useGesteSeance();
  const [ouvert, setOuvert] = useState<Panneau>(null);
  const [motif, setMotif] = useState("");
  const [porteeSuppression, setPorteeSuppression] = useState<Portee>(page.regle ? "all" : "this");
  const [refus, setRefus] = useState<string | null>(null);
  const declencheurs = useRef<Record<string, HTMLButtonElement | null>>({});
  const ident = useId();
  // Le geste fait, le bouton d'en face prend le focus (annuler ↔ rétablir).
  const [focusSur, setFocusSur] = useState<string | null>(null);
  const a = page.annulation;

  useEffect(() => {
    if (focusSur && declencheurs.current[focusSur]) {
      declencheurs.current[focusSur]?.focus();
      setFocusSur(null);
    }
  }, [focusSur, a?.annulee]);

  const ouvrir = (p: Panneau) => {
    setRefus(null);
    setMotif("");
    setOuvert(p);
  };
  const fermer = (p: Exclude<Panneau, null>) => {
    setOuvert(null);
    setRefus(null);
    requestAnimationFrame(() => declencheurs.current[p]?.focus());
  };
  const agir = (g: GesteSeance, apres: () => void) => {
    if (geste.isPending) return;
    setRefus(null);
    geste.mutate(g, { onSuccess: apres, onError: (e) => setRefus(messageSeance(e)) });
  };
  const occupe = geste.isPending;

  const panneau = (p: Exclude<Panneau, null>, titre: string, corps: ReactNode, oui: string, faire: () => void, style = danger) => (
    <div id={`${ident}-${p}`} role="group" aria-labelledby={`${ident}-${p}-titre`} className="flex flex-col gap-3 rounded-xl bg-fond-vide p-3 ring-1 ring-inset ring-encre/10">
      <h4 id={`${ident}-${p}-titre`} className="m-0 text-[15px] font-bold text-encre">
        {titre}
      </h4>
      {corps}
      {refus && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          {refus}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="button" onClick={faire} aria-disabled={occupe || undefined} className={style}>
          {oui}
        </button>
        <button type="button" onClick={() => fermer(p)} className={secondaire}>
          {p === "retablir" ? "Non, la laisser annulée" : "Non, la garder"}
        </button>
      </div>
    </div>
  );

  const declencheur = (p: Exclude<Panneau, null>, libelle: string, classe = secondaire) => (
    <button
      ref={(n) => void (declencheurs.current[p] = n)}
      type="button"
      aria-expanded={ouvert === p}
      aria-controls={ouvert === p ? `${ident}-${p}` : undefined}
      onClick={() => (ouvert === p ? fermer(p) : ouvrir(p))}
      className={classe}
    >
      {libelle}
    </button>
  );

  return (
    <section aria-labelledby={`${ident}-titre`} className={`${carte} flex flex-col gap-4`}>
      <h3 id={`${ident}-titre`} className={titreSection}>
        Annuler ou supprimer
      </h3>
      {/* Annuler d'abord : le geste réversible avant celui qui efface (v1 `_menu`). */}
      {a?.possible && (
        <div className="flex flex-col gap-2">
          <div>{declencheur("annuler", "Annuler la séance…")}</div>
          {ouvert === "annuler" &&
            panneau(
              "annuler",
              "Annuler cette séance ?",
              <>
                <p className="m-0 text-sm text-encre-douce">
                  La séance reste au calendrier, marquée annulée. Les rappels se taisent, les participants et les organisateurs sont prévenus. On peut la rétablir à
                  tout moment.
                </p>
                <label className={etiquette}>
                  Motif (facultatif)
                  <input value={motif} onChange={(e) => setMotif(e.target.value)} maxLength={200} placeholder="Reporté, trop peu d'inscrits, météo…" className={champ} />
                </label>
              </>,
              "Oui, annuler la séance",
              () =>
                agir({ geste: "annuler", id, motif: motif.trim() }, () => {
                  setOuvert(null);
                  annoncer("Séance annulée.");
                  setFocusSur("retablir");
                }),
            )}
        </div>
      )}
      {a?.retablir && (
        <div className="flex flex-col gap-2">
          <div>{declencheur("retablir", "Rétablir la séance")}</div>
          {ouvert === "retablir" &&
            panneau(
              "retablir",
              "Rétablir cette séance ?",
              <p className="m-0 text-sm text-encre-douce">Les rappels repartiront.</p>,
              "Oui, rétablir",
              () =>
                agir({ geste: "retablir", id }, () => {
                  setOuvert(null);
                  annoncer("Séance rétablie.");
                  setFocusSur("annuler");
                }),
              `${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`,
            )}
        </div>
      )}
      <div className="flex flex-col gap-2">
        <div>{declencheur("supprimer", "Supprimer la séance…", `${bouton} border-2 border-alerte bg-white text-alerte`)}</div>
        {ouvert === "supprimer" &&
          panneau(
            "supprimer",
            page.serie && porteeSuppression === "all" ? "Supprimer toute la série ?" : "Supprimer cette séance ?",
            page.serie ? (
              <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0">
                <legend className="mb-1 p-0 text-sm font-bold text-encre">Supprimer</legend>
                {(
                  [
                    ["this", "Cet événement"],
                    ["following", "Cet événement et les suivants"],
                    ["all", "Toute la série"],
                  ] as [Portee, string][]
                ).map(([valeur, libelle]) => (
                  <label key={valeur} className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
                    <input
                      type="radio"
                      name={`${ident}-suppression`}
                      value={valeur}
                      checked={porteeSuppression === valeur}
                      onChange={() => setPorteeSuppression(valeur)}
                      className="h-5 w-5 accent-prune"
                    />
                    {libelle}
                  </label>
                ))}
              </fieldset>
            ) : (
              <p className="m-0 text-sm text-encre-douce">Elle part à la corbeille du projet.</p>
            ),
            "Oui, supprimer",
            () =>
              agir({ geste: "supprimer", id, ...(page.serie ? { portee: porteeSuppression } : {}) }, () =>
                navigate(page.retour.replace(/^\/app/, ""), { state: { annonce: ANNONCES.supprimee } }),
              ),
          )}
      </div>
    </section>
  );
}
