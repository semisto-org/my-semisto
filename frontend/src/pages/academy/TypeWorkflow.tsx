import { Fragment, useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useDeplacerEtape,
  useEmailDejaEnPlace,
  useEnregistrerEtape,
  useRemplirWorkflow,
  useRolesWorkflow,
  useSupprimerEtape,
  useWorkflowType,
  type ActionEcrite,
  type ActionWorkflow,
  type DejaEnPlace,
  type EtapeType,
  type Genre,
  type PhaseWorkflow,
  type WorkflowDuType,
} from "../../api/academyTypes";
import { useMe } from "../../api/me";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { EditeurDocument } from "../messagerie/EditeurRiche";
import { envoyerFichier } from "../../api/envoiDirect";
import { assainir, corpsGardable } from "../messagerie/riche";
import { AccesReserve, Ariane, bouton, carte, ErreurChargement, focus, Introuvable } from "./Entete";
import { ChoixVue, ParRole } from "./WorkflowParRole";

// Le workflow d'un type d'activité, d'après la toile de l'écran v1
// `/academio/types/:id/workflow` : les six phases dans l'ordre de vie d'une
// session, leurs étapes et ce que chacune crée (tâches, emails, événements),
// les emails automatiques déjà en place, et qui tient chaque rôle par défaut.
//
// C'est aussi l'éditeur : partir du workflow conseillé ou d'une copie, ajouter,
// régler et supprimer une étape (le formulaire s'ouvre à sa place), la monter
// ou la descendre dans sa phase (des boutons, pas de glisser-déposer), allumer
// ou éteindre un email déjà en place, choisir les rôles. Tout s'enregistre d'un
// bouton ; le focus revient au geste qui l'a quitté, ou au nouvel élément.

const champ = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const etiquette = "text-sm font-bold text-encre";
const aide = "m-0 text-sm text-texte-discret";
const petitBouton = `inline-flex min-h-11 min-w-11 items-center justify-center rounded-full border border-encre/20 px-3 text-sm font-bold text-encre no-underline aria-disabled:opacity-40 ${focus}`;

const PUCES: Record<Genre, string> = {
  task: "bg-tuile-lavande text-encre",
  email: "bg-tuile-lavande text-encre",
  event: "bg-tuile-ble text-ton-attention",
};

const VARIABLE = /\{([a-z_]+)\}/g;
const variablesCitees = (texte: string) => [...texte.matchAll(VARIABLE)].map((m) => m[1]!);
const majuscule = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);
const pluriel = (n: number, un: string, plusieurs: string) => `${n} ${n > 1 ? plusieurs : un}`;

// Le formulaire ouvert : une étape existante, ou une neuve au bout d'une phase.
// `apres` : l'étape d'avant, quand la neuve s'insère entre deux étapes (le « + » de la toile v1).
type Ouvert = { id: number } | { phase: string; apres?: number };

// Les boutons qu'on retrouve après un geste, par clé : « modifier-12 »,
// « haut-12 », « ajouter-before », « interrupteur-balance »…
type Focus = (cle: string) => void;

export function TypeWorkflow() {
  const { id: brut } = useParams();
  const id = Number(brut);
  const me = useMe();
  const lentille = me.data ? me.data.grants.includes("academio") : null;
  const workflow = useWorkflowType(id, lentille === true && Number.isInteger(id));
  const [ouvert, setOuvert] = useState<Ouvert | null>(null);
  // « Par rôle » se garde dans l'adresse (?view=roles&role=trainers) : un lien
  // partagé à l'équipe ouvre le parcours d'un rôle.
  const [params, setParams] = useSearchParams();
  const vue = params.get("view") === "roles" ? "roles" : "phases";
  const changerVue = (v: "phases" | "roles", role?: string) => {
    const p = new URLSearchParams(params);
    if (v === "roles") p.set("view", "roles");
    else p.delete("view");
    if (v === "roles" && role) p.set("role", role);
    if (v === "phases") p.delete("role");
    setParams(p, { replace: true });
  };
  const [annonce, setAnnonce] = useState("");
  const titre = useRef<HTMLHeadingElement>(null);
  const cibles = useRef(new Map<string, HTMLElement>());
  const aFocaliser = useRef<string | null>(null);

  // Le focus voulu après un geste : posé quand l'élément existe (après le
  // rechargement du workflow), jamais perdu sur le corps de la page.
  const focaliser: Focus = (cle) => {
    aFocaliser.current = cle;
    window.requestAnimationFrame(() => {
      const el = cle === "titre" ? titre.current : cibles.current.get(cle);
      if (el) {
        el.focus();
        aFocaliser.current = null;
      }
    });
  };
  useEffect(() => {
    const cle = aFocaliser.current;
    if (!cle) return;
    const el = cle === "titre" ? titre.current : cibles.current.get(cle);
    if (el) {
      el.focus();
      aFocaliser.current = null;
    }
  });
  const cible = (cle: string) => (el: HTMLElement | null) => {
    if (el) cibles.current.set(cle, el);
    else cibles.current.delete(cle);
  };

  const refuse = lentille === false || (workflow.error instanceof ApiError && workflow.error.status === 403);
  const absent = !Number.isInteger(id) || (workflow.error instanceof ApiError && workflow.error.status === 404);
  const w = workflow.data;
  const total = w ? w.phases.reduce((n, p) => n + p.etapes.length, 0) : 0;

  return (
    <div className="flex max-w-page flex-col gap-6">
      <Ariane
        miettes={[
          { libelle: "Academy", vers: "/academy" },
          { libelle: "Types d'activité", vers: "/academy/types" },
          ...(w ? [{ libelle: w.type.nom, vers: `/academy/types/${w.type.id}` }] : []),
          { libelle: "Workflow" },
        ]}
      />
      {refuse ? (
        <AccesReserve />
      ) : absent ? (
        <Introuvable retour="/academy/types" />
      ) : workflow.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du workflow…
        </p>
      ) : workflow.isError || !w ? (
        <ErreurChargement quoi="le workflow" reessayer={() => void workflow.refetch()} />
      ) : (
        <>
          <header className="flex min-w-0 max-w-3xl flex-wrap items-end justify-between gap-4">
            <div className="flex min-w-0 flex-col gap-1">
              <p className="m-0 flex items-center gap-2 text-xs font-bold uppercase tracking-[0.13em] text-texte-discret">
                <span aria-hidden="true" className="inline-block h-2.5 w-2.5 rounded-full" style={{ background: w.type.couleur }} />
                <span className="break-words">{w.type.nom}</span>
              </p>
              <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight focus:outline-none">
                Workflow
              </h1>
              <p className="m-0 text-encre-douce">{total === 0 ? "Aucune étape" : pluriel(total, "étape", "étapes")}</p>
            </div>
            {total > 0 && <ChoixVue vue={vue} changer={(v) => changerVue(v)} />}
          </header>

          <p role="status" className="m-0 font-bold text-encre">
            {annonce}
          </p>

          {vue === "roles" && total > 0 ? (
            <ParRole workflow={w} role={params.get("role")} choisir={(r) => changerVue("roles", r)} />
          ) : (
            <>
              {total === 0 && !ouvert && (
                <Remplir
                  workflow={w}
                  annoncer={setAnnonce}
                  focaliser={focaliser}
                  pageBlanche={() => {
                    setOuvert({ phase: "prepare" });
                  }}
                />
              )}

              <ol className="m-0 flex max-w-3xl list-none flex-col gap-4 p-0" aria-label="Phases du workflow">
                {w.phases.map((p, i) => (
                  <Phase
                    key={p.cle}
                    phase={p}
                    numero={i + 1}
                    workflow={w}
                    ouvert={ouvert}
                    ouvrir={setOuvert}
                    annoncer={setAnnonce}
                    focaliser={focaliser}
                    cible={cible}
                  />
                ))}
              </ol>

              <Roles workflow={w} annoncer={setAnnonce} />
            </>
          )}
        </>
      )}
    </div>
  );
}

// ── Remplir un workflow vide ────────────────────────────────────────────────

function Remplir({
  workflow,
  annoncer,
  focaliser,
  pageBlanche,
}: {
  workflow: WorkflowDuType;
  annoncer: (s: string) => void;
  focaliser: Focus;
  pageBlanche: () => void;
}) {
  const remplir = useRemplirWorkflow(workflow.type.id);
  const [source, setSource] = useState(String(workflow.copier_depuis[0]?.id ?? ""));
  const [erreur, setErreur] = useState("");
  const lancer = (depuis: number | null) => {
    if (remplir.isPending) return;
    setErreur("");
    remplir.mutate(
      { depuis },
      {
        onSuccess: () => {
          const nom = workflow.copier_depuis.find((s) => s.id === depuis)?.nom;
          annoncer(depuis === null ? "Le workflow conseillé est en place. Ajuste-le étape par étape." : `Le workflow de « ${nom} » a été copié.`);
          focaliser("titre");
        },
        onError: () => setErreur("Le workflow n'a pas pu être rempli. Réessaie."),
      },
    );
  };
  return (
    <section aria-labelledby="workflow-vide" className={`${carte} flex max-w-3xl flex-col gap-3 p-4 sm:p-6`}>
      <h2 id="workflow-vide" className="m-0 text-lg font-black text-encre">
        Pas encore de workflow pour cette activité
      </h2>
      <p className="m-0 text-encre-douce">
        Pars du déroulé conseillé : définir l'essentiel, publier, infos pratiques aux participant·es et à l'équipe, fin de journée, dépenses, clôture. Tu
        l'ajustes ensuite étape par étape.
      </p>
      {erreur && (
        <p role="alert" className="m-0 font-bold text-encre">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap items-end gap-3">
        <button
          type="button"
          onClick={() => lancer(null)}
          aria-disabled={remplir.isPending || undefined}
          className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}
        >
          Partir du workflow conseillé
        </button>
        {workflow.copier_depuis.length > 0 && (
          <div className="flex flex-wrap items-end gap-2">
            <ListeCherchable
              etiquette="ou copier celui de"
              etiquetteVisible={etiquette}
              inputId="copier-depuis"
              className="min-w-56"
              options={workflow.copier_depuis.map((s) => ({ valeur: String(s.id), libelle: s.nom }))}
              valeur={source}
              onChoisir={setSource}
            />
            <button type="button" onClick={() => lancer(Number(source))} aria-disabled={remplir.isPending || undefined} className={petitBouton}>
              Copier
            </button>
          </div>
        )}
        <button type="button" onClick={pageBlanche} className={`inline-flex min-h-11 items-center text-[15px] font-bold text-encre-douce underline ${focus}`}>
          Partir d'une page blanche
        </button>
      </div>
    </section>
  );
}

// ── Une phase ───────────────────────────────────────────────────────────────

type PropsPhase = {
  phase: PhaseWorkflow;
  numero: number;
  workflow: WorkflowDuType;
  ouvert: Ouvert | null;
  ouvrir: (o: Ouvert | null) => void;
  annoncer: (s: string) => void;
  focaliser: Focus;
  cible: (cle: string) => (el: HTMLElement | null) => void;
};

function Phase({ phase, numero, workflow, ouvert, ouvrir, annoncer, focaliser, cible }: PropsPhase) {
  const n = phase.etapes.length;
  const deplacer = useDeplacerEtape(workflow.type.id);
  const neuveIci = ouvert !== null && "phase" in ouvert && ouvert.phase === phase.cle && ouvert.apres === undefined;
  const apresOuverte = ouvert !== null && "phase" in ouvert && ouvert.phase === phase.cle ? ouvert.apres : undefined;

  const bouger = (etape: EtapeType, sens: "up" | "down", bloque: boolean) => {
    if (bloque || deplacer.isPending) return;
    deplacer.mutate(
      { id: etape.id, sens },
      {
        onSuccess: () => {
          annoncer(`« ${etape.titre} » ${sens === "up" ? "monte" : "descend"} d'un cran.`);
          focaliser(`${sens === "up" ? "haut" : "bas"}-${etape.id}`);
        },
        onError: () => annoncer("L'étape n'a pas bougé. Réessaie."),
      },
    );
  };

  return (
    <li data-testid={`phase-${phase.cle}`} className={`${carte} p-4 sm:p-5`}>
      <section aria-labelledby={`phase-${phase.cle}-titre`}>
        <div className="flex flex-wrap items-start gap-3">
          <span aria-hidden="true" className="grid h-7 w-7 flex-none place-items-center rounded-full bg-encre text-sm font-bold text-white">
            {numero}
          </span>
          <div className="min-w-0 flex-1">
            <h2 id={`phase-${phase.cle}-titre`} className="m-0 text-lg font-black text-encre">
              {phase.libelle}
            </h2>
            <p className="m-0 text-sm text-texte-discret">{majuscule(phase.indice)}</p>
          </div>
          <span className="text-sm text-texte-discret">{n === 0 ? "aucune étape" : pluriel(n, "étape", "étapes")}</span>
        </div>

        {phase.cle === "publish" && (
          <div className="mt-3 rounded-xl border border-ton-succes/20 bg-tuile-pousse px-3.5 py-3 text-sm text-ton-succes">
            <p className="m-0 font-bold">Prête à publier</p>
            <p className="m-0">Une session ne se publie que si ses animateur·rices, ses lieux, les dates de ses séances et ses prix sont renseignés.</p>
          </div>
        )}

        <ul className="m-0 mt-3 flex list-none flex-col gap-2 p-0">
          {phase.etapes.map((e, i) => (
            <Fragment key={e.id}>
              {ouvert && "id" in ouvert && ouvert.id === e.id ? (
                <li>
                  <FormulaireEtape
                    workflow={workflow}
                    etape={e}
                    phase={phase.cle}
                    fermer={(cle) => {
                      ouvrir(null);
                      focaliser(cle ?? `modifier-${e.id}`);
                    }}
                    annoncer={annoncer}
                  />
                </li>
              ) : (
                <Etape
                  etape={e}
                  premier={i === 0}
                  dernier={i === n - 1}
                  occupe={deplacer.isPending}
                  modifier={() => ouvrir({ id: e.id })}
                  bouger={bouger}
                  cible={cible}
                />
              )}
              {apresOuverte === e.id ? (
                <li>
                  <FormulaireEtape
                    workflow={workflow}
                    etape={null}
                    phase={phase.cle}
                    apres={e.id}
                    fermer={(cle) => {
                      ouvrir(null);
                      focaliser(cle ?? `inserer-${e.id}`);
                    }}
                    annoncer={annoncer}
                  />
                </li>
              ) : (
                <li className="flex justify-center">
                  <button
                    ref={cible(`inserer-${e.id}`)}
                    type="button"
                    onClick={() => ouvrir({ phase: phase.cle, apres: e.id })}
                    aria-label={`Insérer une étape ici, après « ${e.titre} »`}
                    className={`inline-flex min-h-11 items-center gap-1 rounded-full px-3 text-sm font-bold text-texte-discret hover:text-encre ${focus}`}
                  >
                    <span aria-hidden="true">+</span> Insérer une étape ici
                  </button>
                </li>
              )}
            </Fragment>
          ))}
          {phase.deja_en_place.map((d) => (
            <Automatique key={d.cle} typeId={workflow.type.id} email={d} annoncer={annoncer} cible={cible} />
          ))}
        </ul>

        {neuveIci ? (
          <div className="mt-2">
            <FormulaireEtape
              workflow={workflow}
              etape={null}
              phase={phase.cle}
              fermer={(cle) => {
                ouvrir(null);
                focaliser(cle ?? `ajouter-${phase.cle}`);
              }}
              annoncer={annoncer}
            />
          </div>
        ) : (
          <button
            ref={cible(`ajouter-${phase.cle}`)}
            type="button"
            onClick={() => ouvrir({ phase: phase.cle })}
            aria-label={`Ajouter une étape à la phase ${phase.libelle}`}
            className={`${petitBouton} mt-2 w-full border-dashed text-encre-douce`}
          >
            + Ajouter une étape
          </button>
        )}
      </section>
    </li>
  );
}

type PropsEtape = {
  etape: EtapeType;
  premier: boolean;
  dernier: boolean;
  occupe: boolean;
  modifier: () => void;
  bouger: (e: EtapeType, sens: "up" | "down", bloque: boolean) => void;
  cible: (cle: string) => (el: HTMLElement | null) => void;
};

function Etape({ etape, premier, dernier, occupe, modifier, bouger, cible }: PropsEtape) {
  const inconnues = [...new Set(etape.actions.flatMap((a) => a.variables_inconnues))];
  return (
    <li data-testid="etape" className="rounded-xl border border-encre/10 p-3">
      <div className="flex flex-wrap items-start gap-x-3 gap-y-1">
        <h3 className="m-0 min-w-0 flex-1 break-words pt-2 text-base font-bold text-encre">{etape.titre}</h3>
        <span className="mt-2 flex-none rounded-full border border-encre/10 bg-fond-vide px-2 py-0.5 text-xs font-bold tabular-nums text-encre">
          {etape.moment}
        </span>
      </div>
      <p className="m-0 text-sm text-texte-discret">{majuscule(etape.moment_phrase)}</p>
      {etape.actions.length > 0 && (
        <ul className="m-0 mt-2 flex list-none flex-wrap gap-1.5 p-0">
          {etape.actions.map((a) => (
            <li key={a.id} className={`inline-flex max-w-full items-center gap-1 break-words rounded-md px-1.5 py-0.5 text-xs ${PUCES[a.genre] ?? PUCES.task}`}>
              <span className="font-bold">{a.genre_libelle}</span>
              <span>· {a.titre}</span>
            </li>
          ))}
        </ul>
      )}
      {inconnues.length > 0 && (
        <p className="m-0 mt-2 text-sm font-bold text-encre">
          Variable inconnue : {inconnues.map((v) => `{${v}}`).join(", ")}. Elle partirait telle quelle dans l'email.
        </p>
      )}
      <div className="mt-2 flex flex-wrap gap-2">
        <button ref={cible(`modifier-${etape.id}`)} type="button" onClick={modifier} aria-label={`Modifier « ${etape.titre} »`} className={petitBouton}>
          Modifier
        </button>
        <button
          ref={cible(`haut-${etape.id}`)}
          type="button"
          onClick={() => bouger(etape, "up", premier)}
          aria-disabled={premier || occupe || undefined}
          aria-label={`Monter « ${etape.titre} »`}
          className={petitBouton}
        >
          <span aria-hidden="true">↑</span>
        </button>
        <button
          ref={cible(`bas-${etape.id}`)}
          type="button"
          onClick={() => bouger(etape, "down", dernier)}
          aria-disabled={dernier || occupe || undefined}
          aria-label={`Descendre « ${etape.titre} »`}
          className={petitBouton}
        >
          <span aria-hidden="true">↓</span>
        </button>
      </div>
    </li>
  );
}

function Automatique({
  typeId,
  email,
  annoncer,
  cible,
}: {
  typeId: number;
  email: DejaEnPlace;
  annoncer: (s: string) => void;
  cible: (cle: string) => (el: HTMLElement | null) => void;
}) {
  const basculer = useEmailDejaEnPlace(typeId);
  return (
    <li data-testid={`automatique-${email.cle}`} className={`rounded-xl border border-dashed border-encre/25 p-3 ${email.actif ? "" : "bg-fond-vide"}`}>
      <p className="m-0 text-xs font-bold uppercase tracking-[0.08em] text-texte-discret">Déjà en place</p>
      <div className="flex flex-wrap items-start gap-x-3 gap-y-1">
        <p className="m-0 min-w-0 flex-1 font-bold text-encre">{email.libelle}</p>
        <span className="flex-none rounded-full border border-encre/10 bg-fond-vide px-2 py-0.5 text-xs font-bold tabular-nums text-encre">{email.moment}</span>
      </div>
      <p className="m-0 mt-1 text-sm text-encre-douce">{email.texte}</p>
      {email.remplace && email.actif && (
        <p className="m-0 mt-1 text-sm text-ton-attention">
          Se tait dans les sessions dont le workflow est lancé : l'email d'infos pratiques ci-dessus le remplace.
        </p>
      )}
      <button
        ref={cible(`interrupteur-${email.cle}`)}
        type="button"
        aria-pressed={email.actif}
        aria-disabled={basculer.isPending || undefined}
        onClick={() => {
          if (basculer.isPending) return;
          basculer.mutate(
            { cle: email.cle, actif: !email.actif },
            {
              onSuccess: () => annoncer(`« ${email.libelle} » est ${email.actif ? "désactivé" : "activé"} pour ce type.`),
              onError: () => annoncer("Le réglage n'a pas changé. Réessaie."),
            },
          );
        }}
        className={`${petitBouton} mt-2 gap-1.5`}
      >
        <span aria-hidden="true" className={`h-2 w-2 rounded-full ${email.actif ? "bg-vert-action" : "bg-piste-switch"}`} />
        <span className={email.actif ? "text-ton-succes" : "text-encre-douce"}>{email.actif ? "Activé" : "Désactivé"}</span>
        <span className="sr-only">{`, ${email.libelle}`}</span>
      </button>
    </li>
  );
}

// ── Le formulaire d'une étape ───────────────────────────────────────────────

type ActionSaisie = {
  cle: number;
  id?: number;
  retiree: boolean;
  genre: Genre;
  titre: string;
  role: string;
  echeance: string;
  verification: string;
  destinataires: string[];
  objet: string;
  message: string;
  // Un message que l'éditeur ne sait pas garder (une vidéo ou un cadre intégré) : lu ici, laissé tel quel.
  messageFige: boolean;
  envoi: string;
  rattrapage: boolean;
  duree: string;
};

let compteur = 0;
const nouvelleCle = () => ++compteur;

const actionVide = (genre: Genre): ActionSaisie => ({
  cle: nouvelleCle(),
  retiree: false,
  genre,
  titre: "",
  role: "",
  echeance: "",
  verification: "",
  destinataires: genre === "email" ? ["participants"] : [],
  objet: "",
  message: "",
  messageFige: false,
  envoi: "auto",
  rattrapage: false,
  duree: genre === "event" ? "60" : "",
});

const depuisApi = (a: ActionWorkflow): ActionSaisie => ({
  cle: nouvelleCle(),
  id: a.id,
  retiree: false,
  genre: a.genre,
  titre: a.titre,
  role: a.role ?? "",
  echeance: a.echeance_jours === null ? "" : String(a.echeance_jours),
  verification: a.verification ?? "",
  destinataires: a.destinataires,
  objet: a.objet,
  message: a.message_source_html ?? a.message,
  messageFige: a.message_editable === undefined ? !corpsGardable(a.message) : !a.message_editable,
  envoi: a.envoi || "auto",
  rattrapage: a.rattrapage,
  duree: a.duree_minutes === null ? "" : String(a.duree_minutes),
});

const nombre = (s: string) => (s.trim() === "" ? null : Number(s));

function versApi(a: ActionSaisie, position: number): ActionEcrite {
  if (a.retiree) return { id: a.id, _destroy: true, kind: a.genre, position, title: a.titre };
  const commun = { ...(a.id ? { id: a.id } : {}), kind: a.genre, position, title: a.titre };
  if (a.genre === "task") return { ...commun, assignee_role: a.role, due_offset_days: nombre(a.echeance), auto_check: a.verification };
  if (a.genre === "email")
    return {
      ...commun,
      recipients: a.destinataires,
      subject: a.objet,
      ...(a.messageFige ? {} : { body: a.message }),
      send_mode: a.envoi,
      catch_up: a.rattrapage,
    };
  return { ...commun, duration_minutes: nombre(a.duree) };
}

type PropsFormulaire = {
  workflow: WorkflowDuType;
  etape: EtapeType | null;
  phase: string;
  // L'étape d'avant, quand la neuve s'insère juste après elle.
  apres?: number;
  fermer: (cleFocus?: string) => void;
  annoncer: (s: string) => void;
};

function FormulaireEtape({ workflow, etape, phase: phaseDepart, apres, fermer, annoncer }: PropsFormulaire) {
  const o = workflow.options;
  const typeId = workflow.type.id;
  const [titre, setTitre] = useState(etape?.titre ?? "");
  const [phase, setPhase] = useState(etape?.phase ?? phaseDepart);
  const [jours, setJours] = useState(String(Math.abs(etape?.decalage ?? 0)));
  const [sens, setSens] = useState((etape?.decalage ?? 0) < 0 ? "before" : "after");
  const [ancre, setAncre] = useState(etape?.ancre ?? o.ancres_par_phase[phaseDepart] ?? "created");
  const [heure, setHeure] = useState(etape?.heure ?? "09:00");
  const [actions, setActions] = useState<ActionSaisie[]>(() => (etape ? etape.actions.map(depuisApi) : [actionVide("task")]));
  const [erreurs, setErreurs] = useState<string[]>([]);
  const [erreurTitre, setErreurTitre] = useState(false);
  const [retrait, setRetrait] = useState("");
  const [confirmer, setConfirmer] = useState(false);
  const enregistrer = useEnregistrerEtape(typeId);
  const supprimer = useSupprimerEtape(typeId);
  const zoneActions = useRef<HTMLDivElement>(null);
  const ajoutTache = useRef<HTMLButtonElement>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const titreConfirmation = useRef<HTMLHeadingElement>(null);
  const prefixe = etape ? `etape-${etape.id}` : `etape-neuve-${phaseDepart}${apres ? `-apres-${apres}` : ""}`;

  useEffect(() => {
    champTitre.current?.focus();
  }, []);

  const maj = (cle: number, champs: Partial<ActionSaisie>) => setActions((liste) => liste.map((a) => (a.cle === cle ? { ...a, ...champs } : a)));
  const visibles = actions.filter((a) => !a.retiree);

  const envoyer = (ev: FormEvent) => {
    ev.preventDefault();
    if (enregistrer.isPending) return;
    setErreurs([]);
    if (!titre.trim()) {
      setErreurTitre(true);
      champTitre.current?.focus();
      return;
    }
    const decalage = (sens === "before" ? -1 : 1) * Math.abs(Number(jours) || 0);
    const ecrites = actions.filter((a) => a.id || !a.retiree).map((a, i) => versApi(a, i));
    enregistrer.mutate(
      {
        id: etape?.id ?? null,
        etape: {
          title: titre,
          phase,
          anchor: ancre,
          offset_days: decalage,
          at_time: heure,
          actions: ecrites,
          ...(!etape && apres ? { insert_after_id: apres } : {}),
        },
      },
      {
        onSuccess: (r) => {
          annoncer(etape ? "Étape enregistrée." : "Étape ajoutée.");
          fermer(`modifier-${etape?.id ?? r.step.id}`);
        },
        onError: (e) => {
          const messages = e instanceof ApiError ? (e.details as { error?: { messages?: string[] } }).error?.messages : undefined;
          setErreurs(messages?.length ? [...new Set(messages)] : ["L'étape n'est pas enregistrée. Réessaie."]);
        },
      },
    );
  };

  const supprimerEtape = () => {
    if (!etape || supprimer.isPending) return;
    supprimer.mutate(etape.id, {
      onSuccess: () => {
        annoncer("Étape supprimée.");
        fermer(`ajouter-${etape.phase}`);
      },
      onError: () => setErreurs(["L'étape n'a pas été supprimée. Réessaie."]),
    });
  };

  const ajouter = (genre: Genre) => {
    setActions((liste) => [...liste, actionVide(genre)]);
    window.requestAnimationFrame(() => zoneActions.current?.querySelector<HTMLElement>("[data-action]:last-of-type input")?.focus());
  };

  const nomGenre = (g: Genre) => o.genres.find((x) => x.cle === g)?.libelle ?? g;
  const visiblesParCle = new Map(visibles.map((a, i) => [a.cle, i + 1]));

  return (
    <form
      onSubmit={envoyer}
      noValidate
      aria-label={etape ? `Étape « ${etape.titre} »` : "Nouvelle étape"}
      className="flex flex-col gap-4 rounded-xl border-2 border-prune bg-white p-3 sm:p-4"
    >
      <h3 className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">{etape ? "Étape" : "Nouvelle étape"}</h3>
      <Champ id={`${prefixe}-titre`} label="Nom de l'étape">
        <input
          ref={champTitre}
          id={`${prefixe}-titre`}
          required
          aria-required="true"
          aria-invalid={erreurTitre || undefined}
          aria-describedby={erreurTitre ? `${prefixe}-titre-erreur` : undefined}
          maxLength={120}
          value={titre}
          onChange={(e) => {
            setTitre(e.target.value);
            if (e.target.value.trim()) setErreurTitre(false);
          }}
          className={champ}
        />
        {erreurTitre && (
          <p id={`${prefixe}-titre-erreur`} className="m-0 text-sm font-bold text-alerte">
            Le nom de l'étape est obligatoire.
          </p>
        )}
      </Champ>
      <Champ id={`${prefixe}-phase`} label="Phase">
        <select id={`${prefixe}-phase`} value={phase} onChange={(e) => setPhase(e.target.value)} className={champ}>
          {o.phases.map((p) => (
            <option key={p.cle} value={p.cle}>
              {p.libelle}
            </option>
          ))}
        </select>
      </Champ>

      <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0">
        <legend className={`${etiquette} mb-1 p-0`}>Moment</legend>
        <p id={`${prefixe}-moment-aide`} className={aide}>
          Les dates se calculent pour chaque session à partir de ses séances. Un module, c'est une suite de journées qui se suivent.
        </p>
        <div className="grid grid-cols-2 gap-2 sm:grid-cols-[6rem_minmax(0,1fr)_7rem]">
          <Champ id={`${prefixe}-jours`} label="Jours">
            <input
              id={`${prefixe}-jours`}
              type="number"
              inputMode="numeric"
              min={0}
              max={365}
              value={jours}
              onChange={(e) => setJours(e.target.value)}
              className={champ}
            />
          </Champ>
          <Champ id={`${prefixe}-sens`} label="Avant, après">
            <select id={`${prefixe}-sens`} value={sens} onChange={(e) => setSens(e.target.value)} className={champ}>
              <option value="before">avant</option>
              <option value="after">après</option>
            </select>
          </Champ>
          <Champ id={`${prefixe}-heure`} label="Heure">
            <input id={`${prefixe}-heure`} type="time" value={heure} onChange={(e) => setHeure(e.target.value)} className={champ} />
          </Champ>
        </div>
        <Champ id={`${prefixe}-ancre`} label="Repère">
          <select id={`${prefixe}-ancre`} value={ancre} onChange={(e) => setAncre(e.target.value)} className={champ}>
            {o.ancres.map((a) => (
              <option key={a.cle} value={a.cle}>
                {a.libelle}
              </option>
            ))}
          </select>
        </Champ>
      </fieldset>

      <section aria-labelledby={`${prefixe}-cree`} className="flex flex-col gap-3">
        <h4 id={`${prefixe}-cree`} className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">
          Ce que l'étape crée
        </h4>
        <div ref={zoneActions} className="flex flex-col gap-3">
          {visibles.map((a) => (
            <BlocAction
              key={a.cle}
              action={a}
              numero={visiblesParCle.get(a.cle)!}
              nomGenre={nomGenre(a.genre)}
              prefixe={`${prefixe}-action-${a.cle}`}
              workflow={workflow}
              maj={(champs) => maj(a.cle, champs)}
              retirer={() => {
                if (a.id) maj(a.cle, { retiree: true });
                else setActions((liste) => liste.filter((x) => x.cle !== a.cle));
                setRetrait(a.genre === "task" ? "Tâche retirée." : a.genre === "email" ? "Email retiré." : "Événement retiré.");
                ajoutTache.current?.focus();
              }}
            />
          ))}
        </div>
        <p role="status" className="sr-only">
          {retrait}
        </p>
        <div className="flex flex-wrap gap-2">
          {o.genres.map((g) => (
            <button
              key={g.cle}
              ref={g.cle === "task" ? ajoutTache : undefined}
              type="button"
              onClick={() => {
                setRetrait("");
                ajouter(g.cle as Genre);
              }}
              className={`${petitBouton} border-dashed`}
            >
              + {g.libelle}
            </button>
          ))}
        </div>
      </section>

      {erreurs.length > 0 && (
        <div role="alert" className="rounded-xl border border-alerte/30 bg-tuile-rose p-3 text-ton-erreur">
          <p className="m-0 font-bold">L'étape n'est pas enregistrée.</p>
          <ul className="mb-0 mt-1 pl-5">
            {erreurs.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <div className="flex flex-wrap items-center gap-3 border-t border-encre/10 pt-3">
        <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {enregistrer.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={() => fermer()} className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}>
          Annuler
        </button>
        {etape && !confirmer && (
          <button
            type="button"
            onClick={() => {
              setConfirmer(true);
              window.requestAnimationFrame(() => titreConfirmation.current?.focus());
            }}
            className={`${petitBouton.replace("border border-encre/20", "border-2 border-alerte bg-white").replace("text-encre", "text-alerte")} ml-auto`}
          >
            Supprimer l'étape
          </button>
        )}
      </div>

      {etape && confirmer && (
        <section aria-labelledby={`${prefixe}-confirmer`} className="rounded-xl border border-alerte/30 bg-tuile-rose p-3">
          <h4 id={`${prefixe}-confirmer`} ref={titreConfirmation} tabIndex={-1} className="m-0 break-words text-base font-black text-encre focus:outline-none">
            Supprimer « {etape.titre} » ?
          </h4>
          <p className="mb-3 mt-1 text-encre">
            {etape.actions.length === 0
              ? "L'étape n'a rien à créer. Elle disparaît du workflow de l'activité."
              : etape.actions.length === 1
                ? "Sa tâche, son email ou son événement disparaît avec elle, pour les sessions à venir."
                : `Les ${etape.actions.length} choses qu'elle crée disparaissent avec elle, pour les sessions à venir.`}
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              onClick={supprimerEtape}
              aria-disabled={supprimer.isPending || undefined}
              className={`${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}
            >
              {supprimer.isPending ? "Suppression…" : "Supprimer l'étape"}
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirmer(false);
                window.requestAnimationFrame(() => champTitre.current?.focus());
              }}
              className={petitBouton}
            >
              Garder l'étape
            </button>
          </div>
        </section>
      )}
    </form>
  );
}

function Champ({ id, label, indice, children }: { id: string; label: string; indice?: string; children: ReactNode }) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={id} className={etiquette}>
        {label}
      </label>
      {children}
      {indice && (
        <p id={`${id}-aide`} className={aide}>
          {indice}
        </p>
      )}
    </div>
  );
}

type PropsAction = {
  action: ActionSaisie;
  numero: number;
  nomGenre: string;
  prefixe: string;
  workflow: WorkflowDuType;
  maj: (champs: Partial<ActionSaisie>) => void;
  retirer: () => void;
};

function BlocAction({ action: a, numero, nomGenre, prefixe, workflow, maj, retirer }: PropsAction) {
  const o = workflow.options;
  const inconnues = a.genre === "email" ? [...new Set(variablesCitees(`${a.objet} ${a.message}`).filter((v) => !o.variables.includes(v)))] : [];
  const libelleTitre = a.genre === "task" ? "Tâche à faire" : a.genre === "email" ? "Nom de l'email" : "Titre de l'événement";
  return (
    <div data-action className="flex flex-col gap-3 rounded-xl border border-encre/10 p-3" aria-label={`${nomGenre} ${numero}`} role="group">
      <div className="flex items-center gap-2">
        <span className={`rounded-md px-2 py-0.5 text-sm font-bold ${PUCES[a.genre]}`}>{nomGenre}</span>
        <span className="flex-1" />
        <button type="button" onClick={retirer} aria-label={`Retirer : ${nomGenre.toLowerCase()} ${a.titre.trim() || numero}`} className={petitBouton}>
          Retirer
        </button>
      </div>
      <Champ id={`${prefixe}-titre`} label={libelleTitre}>
        <input id={`${prefixe}-titre`} value={a.titre} onChange={(e) => maj({ titre: e.target.value })} className={champ} />
      </Champ>

      {a.genre === "task" && (
        <>
          <Champ id={`${prefixe}-role`} label="Assignée à">
            <select id={`${prefixe}-role`} value={a.role} onChange={(e) => maj({ role: e.target.value })} className={champ}>
              <option value="">Personne en particulier</option>
              {o.roles.map((r) => (
                <option key={r.cle} value={r.cle}>
                  {r.libelle}
                </option>
              ))}
            </select>
          </Champ>
          <Champ id={`${prefixe}-echeance`} label="Échéance (jours)" indice="Après le moment de l'étape. 0 : le jour même.">
            <input
              id={`${prefixe}-echeance`}
              type="number"
              inputMode="numeric"
              min={0}
              max={365}
              value={a.echeance}
              onChange={(e) => maj({ echeance: e.target.value })}
              aria-describedby={`${prefixe}-echeance-aide`}
              className={champ}
            />
          </Champ>
          <Champ id={`${prefixe}-verification`} label="Se coche toute seule quand" indice="La tâche se coche dès que la donnée existe dans la session.">
            <select
              id={`${prefixe}-verification`}
              value={a.verification}
              onChange={(e) => maj({ verification: e.target.value })}
              aria-describedby={`${prefixe}-verification-aide`}
              className={champ}
            >
              <option value="">Jamais : on la coche à la main</option>
              {o.verifications.map((v) => (
                <option key={v.cle} value={v.cle}>
                  {v.libelle}
                </option>
              ))}
            </select>
          </Champ>
        </>
      )}

      {a.genre === "email" && (
        <>
          <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0">
            <legend className={`${etiquette} mb-1 p-0`}>Destinataires</legend>
            <div className="flex flex-wrap gap-x-5">
              {o.destinataires.map((d) => (
                <label key={d.cle} htmlFor={`${prefixe}-dest-${d.cle}`} className="inline-flex min-h-11 cursor-pointer items-center gap-3 text-[15px]">
                  <input
                    id={`${prefixe}-dest-${d.cle}`}
                    type="checkbox"
                    checked={a.destinataires.includes(d.cle)}
                    onChange={(e) => maj({ destinataires: e.target.checked ? [...a.destinataires, d.cle] : a.destinataires.filter((x) => x !== d.cle) })}
                    className={`h-5 w-5 flex-none accent-prune ${focus}`}
                  />
                  {d.libelle}
                </label>
              ))}
            </div>
          </fieldset>
          <p className={aide}>Envoyé depuis formations@semisto.org. Les réponses y arrivent.</p>
          <Champ id={`${prefixe}-objet`} label="Objet">
            <input id={`${prefixe}-objet`} value={a.objet} onChange={(e) => maj({ objet: e.target.value })} className={champ} />
          </Champ>
          <div className="flex flex-col gap-1">
            <span id={`${prefixe}-message-label`} className={etiquette}>
              Message
            </span>
            {a.messageFige ? (
              <>
                <div
                  role="group"
                  aria-labelledby={`${prefixe}-message-label`}
                  className="break-words rounded-xl border border-encre/10 bg-fond-vide/60 px-3 py-2 text-[15px] text-encre"
                  dangerouslySetInnerHTML={{ __html: assainir(a.message, true) }}
                />
                <p className={aide}>Ce message porte un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : il reste tel quel.</p>
              </>
            ) : (
              <div className="rounded-xl border border-encre/20 bg-white">
                <EditeurDocument
                  id={`${prefixe}-message`}
                  label="Message"
                  labelledBy={`${prefixe}-message-label`}
                  initial={a.message}
                  describedBy={`${prefixe}-variables`}
                  televerser={(f) => envoyerFichier(f, { hubId: null })}
                  onChange={(html) => maj({ message: html })}
                />
              </div>
            )}
            <p id={`${prefixe}-variables`} className={aide}>
              Variables : {o.variables.map((v) => `{${v}}`).join(" ")}
            </p>
          </div>
          <p aria-live="polite" className="m-0 text-sm font-bold text-encre">
            {inconnues.length > 0 ? `Variable inconnue : ${inconnues.map((v) => `{${v}}`).join(", ")}. Elle partirait telle quelle dans l'email.` : ""}
          </p>
          <Champ id={`${prefixe}-envoi`} label="Envoi">
            <select id={`${prefixe}-envoi`} value={a.envoi} onChange={(e) => maj({ envoi: e.target.value })} className={champ}>
              {o.envois.map((m) => (
                <option key={m.cle} value={m.cle}>
                  {m.libelle}
                </option>
              ))}
            </select>
          </Champ>
          <label htmlFor={`${prefixe}-rattrapage`} className="inline-flex min-h-11 cursor-pointer items-center gap-3 text-[15px]">
            <input
              id={`${prefixe}-rattrapage`}
              type="checkbox"
              checked={a.rattrapage}
              onChange={(e) => maj({ rattrapage: e.target.checked })}
              className={`h-5 w-5 flex-none accent-prune ${focus}`}
            />
            L'envoyer aussi aux inscrit·es arrivé·es après l'envoi
          </label>
        </>
      )}

      {a.genre === "event" && (
        <>
          <Champ id={`${prefixe}-duree`} label="Durée (minutes)">
            <input
              id={`${prefixe}-duree`}
              type="number"
              inputMode="numeric"
              min={15}
              max={1440}
              step={15}
              value={a.duree}
              onChange={(e) => maj({ duree: e.target.value })}
              className={champ}
            />
          </Champ>
          <p className={aide}>Posé dans le calendrier du QG Academy, au moment de l'étape, avec le nom de la session.</p>
        </>
      )}
    </div>
  );
}

// ── Qui fait quoi ───────────────────────────────────────────────────────────

function Roles({ workflow, annoncer }: { workflow: WorkflowDuType; annoncer: (s: string) => void }) {
  const [choix, setChoix] = useState<Record<string, string>>(() => Object.fromEntries(workflow.roles.map((r) => [r.cle, r.choisi ? String(r.choisi) : ""])));
  const [erreur, setErreur] = useState("");
  const enregistrer = useRolesWorkflow(workflow.type.id);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    setErreur("");
    enregistrer.mutate(Object.fromEntries(Object.entries(choix).map(([k, v]) => [k, v === "" ? "" : Number(v)])), {
      onSuccess: () => annoncer("Les rôles sont enregistrés."),
      onError: () => setErreur("Les rôles ne sont pas enregistrés. Réessaie."),
    });
  };
  return (
    <section aria-labelledby="roles-titre" className={`${carte} flex max-w-3xl flex-col gap-3 p-4 sm:p-6`}>
      <h2 id="roles-titre" className="m-0 text-lg font-black text-encre">
        Qui fait quoi
      </h2>
      <p className={aide}>
        Les tâches du workflow vont à la personne qui tient le rôle. Chaque session peut changer ce choix dans son onglet « Workflow ». Les animateur·rices
        n'ont pas de compte : sans personne choisie, leurs tâches vont à la coordination.
      </p>
      <form onSubmit={envoyer} className="flex flex-col gap-3">
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          {workflow.roles.map((r) => (
            <ListeCherchable
              key={r.cle}
              etiquette={r.libelle}
              etiquetteVisible={etiquette}
              inputId={`role-${r.cle}`}
              options={[{ valeur: "", libelle: r.vide }, ...workflow.personnes.map((p) => ({ valeur: String(p.id), libelle: p.nom }))]}
              valeur={choix[r.cle] ?? ""}
              onChoisir={(v) => setChoix({ ...choix, [r.cle]: v })}
            />
          ))}
        </div>
        {erreur && (
          <p role="alert" className="m-0 font-bold text-encre">
            {erreur}
          </p>
        )}
        <button
          type="submit"
          aria-disabled={enregistrer.isPending || undefined}
          className={`${bouton} self-start bg-encre text-white aria-disabled:opacity-60`}
        >
          {enregistrer.isPending ? "Enregistrement…" : "Enregistrer les rôles"}
        </button>
      </form>
    </section>
  );
}
