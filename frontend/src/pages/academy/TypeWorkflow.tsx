import { Fragment, useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useMoveStep,
  useAlreadyEmailInPlace,
  useSaveStep,
  useFillWorkflow,
  useRolesWorkflow,
  useDeleteStep,
  useWorkflowType,
  type WrittenAction,
  type ActionWorkflow,
  type AlreadyInPlace,
  type StepType,
  type Kind,
  type PhaseWorkflow,
  type WorkflowOfType,
} from "../../api/academyTypes";
import { useMe } from "../../api/me";
import { SearchableList } from "../../ui/SearchableList";
import { DocumentEditor } from "../messaging/RichEditor";
import { sendFile } from "../../api/directUpload";
import { sanitize, keepableBody } from "../messaging/rich";
import { BookedAccess, Ariane, button as buttonClass, card as cardClass, LoadingError, focus, NotFound } from "./Header";
import { ViewChoice, ByRole } from "./WorkflowByRole";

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

const fieldClass = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const labelClass = "text-sm font-bold text-encre";
const helpClass = "m-0 text-sm text-texte-discret";
const smallButtonClass = `inline-flex min-h-11 min-w-11 items-center justify-center rounded-full border border-encre/20 px-3 text-sm font-bold text-encre no-underline aria-disabled:opacity-40 ${focus}`;

const BULLETS: Record<Kind, string> = {
  task: "bg-tuile-lavande text-encre",
  email: "bg-tuile-lavande text-encre",
  event: "bg-tuile-ble text-ton-attention",
};

const VARIABLE = /\{([a-z_]+)\}/g;
const quotedVariable = (text: string) => [...text.matchAll(VARIABLE)].map((m) => m[1]!);
const uppercase = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);
const plural = (n: number, a: string, several: string) => `${n} ${n > 1 ? several : a}`;

// Le formulaire ouvert : une étape existante, ou une neuve au bout d'une phase.
// `apres` : l'étape d'avant, quand la neuve s'insère entre deux étapes (le « + » de la toile v1).
type Open = { id: number } | { phase: string; apres?: number };

// Les boutons qu'on retrouve après un geste, par clé : « modifier-12 »,
// « haut-12 », « ajouter-before », « interrupteur-balance »…
type Focus = (key: string) => void;

export function TypeWorkflow() {
  const { id: raw } = useParams();
  const id = Number(raw);
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("academio") : null;
  const workflow = useWorkflowType(id, lens === true && Number.isInteger(id));
  const [isOpen, setOpen] = useState<Open | null>(null);
  // « Par rôle » se garde dans l'adresse (?view=roles&role=trainers) : un lien
  // partagé à l'équipe ouvre le parcours d'un rôle.
  const [params, setParams] = useSearchParams();
  const view = params.get("view") === "roles" ? "roles" : "phases";
  const changeView = (v: "phases" | "roles", role?: string) => {
    const p = new URLSearchParams(params);
    if (v === "roles") p.set("view", "roles");
    else p.delete("view");
    if (v === "roles" && role) p.set("role", role);
    if (v === "phases") p.delete("role");
    setParams(p, { replace: true });
  };
  const [announcement, setAnnouncement] = useState("");
  const title = useRef<HTMLHeadingElement>(null);
  const targets = useRef(new Map<string, HTMLElement>());
  const toFocus = useRef<string | null>(null);

  // Le focus voulu après un geste : posé quand l'élément existe (après le
  // rechargement du workflow), jamais perdu sur le corps de la page.
  const focusOn: Focus = (key) => {
    toFocus.current = key;
    window.requestAnimationFrame(() => {
      const el = key === "titre" ? title.current : targets.current.get(key);
      if (el) {
        el.focus();
        toFocus.current = null;
      }
    });
  };
  useEffect(() => {
    const key = toFocus.current;
    if (!key) return;
    const el = key === "titre" ? title.current : targets.current.get(key);
    if (el) {
      el.focus();
      toFocus.current = null;
    }
  });
  const target = (key: string) => (el: HTMLElement | null) => {
    if (el) targets.current.set(key, el);
    else targets.current.delete(key);
  };

  const refuse = lens === false || (workflow.error instanceof ApiError && workflow.error.status === 403);
  const absent = !Number.isInteger(id) || (workflow.error instanceof ApiError && workflow.error.status === 404);
  const w = workflow.data;
  const total = w ? w.phases.reduce((n, p) => n + p.etapes.length, 0) : 0;

  return (
    <div className="flex max-w-page flex-col gap-6">
      <Ariane
        breadcrumbs={[
          { libelle: "Academy", to: "/academy" },
          { libelle: "Types d'activité", to: "/academy/types" },
          ...(w ? [{ libelle: w.type.nom, to: `/academy/types/${w.type.id}` }] : []),
          { libelle: "Workflow" },
        ]}
      />
      {refuse ? (
        <BookedAccess />
      ) : absent ? (
        <NotFound retour="/academy/types" />
      ) : workflow.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du workflow…
        </p>
      ) : workflow.isError || !w ? (
        <LoadingError quoi="le workflow" retry={() => void workflow.refetch()} />
      ) : (
        <>
          <header className="flex min-w-0 max-w-3xl flex-wrap items-end justify-between gap-4">
            <div className="flex min-w-0 flex-col gap-1">
              <p className="m-0 flex items-center gap-2 text-xs font-bold uppercase tracking-[0.13em] text-texte-discret">
                <span aria-hidden="true" className="inline-block h-2.5 w-2.5 rounded-full" style={{ background: w.type.couleur }} />
                <span className="break-words">{w.type.nom}</span>
              </p>
              <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(1.9rem,5vw,2.6rem)] font-black leading-tight focus:outline-none">
                Workflow
              </h1>
              <p className="m-0 text-encre-douce">{total === 0 ? "Aucune étape" : plural(total, "étape", "étapes")}</p>
            </div>
            {total > 0 && <ViewChoice vue={view} change={(v) => changeView(v)} />}
          </header>

          <p role="status" className="m-0 font-bold text-encre">
            {announcement}
          </p>

          {view === "roles" && total > 0 ? (
            <ByRole workflow={w} role={params.get("role")} choose={(r) => changeView("roles", r)} />
          ) : (
            <>
              {total === 0 && !isOpen && (
                <Fill
                  workflow={w}
                  announce={setAnnouncement}
                  focus={focusOn}
                  pageBlanche={() => {
                    setOpen({ phase: "prepare" });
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
                    ouvert={isOpen}
                    ouvrir={setOpen}
                    announce={setAnnouncement}
                    focus={focusOn}
                    cible={target}
                  />
                ))}
              </ol>

              <Roles workflow={w} announce={setAnnouncement} />
            </>
          )}
        </>
      )}
    </div>
  );
}

// ── Remplir un workflow vide ────────────────────────────────────────────────

function Fill({
  workflow,
  announce,
  focus: focusOn,
  pageBlanche,
}: {
  workflow: WorkflowOfType;
  announce: (s: string) => void;
  focus: Focus;
  pageBlanche: () => void;
}) {
  const fill = useFillWorkflow(workflow.type.id);
  const [source, setSource] = useState(String(workflow.copier_depuis[0]?.id ?? ""));
  const [error, setError] = useState("");
  const launch = (from: number | null) => {
    if (fill.isPending) return;
    setError("");
    fill.mutate(
      { depuis: from },
      {
        onSuccess: () => {
          const name = workflow.copier_depuis.find((s) => s.id === from)?.nom;
          announce(from === null ? "Le workflow conseillé est en place. Ajuste-le étape par étape." : `Le workflow de « ${name} » a été copié.`);
          focusOn("titre");
        },
        onError: () => setError("Le workflow n'a pas pu être rempli. Réessaie."),
      },
    );
  };
  return (
    <section aria-labelledby="workflow-vide" className={`${cardClass} flex max-w-3xl flex-col gap-3 p-4 sm:p-6`}>
      <h2 id="workflow-vide" className="m-0 text-lg font-black text-encre">
        Pas encore de workflow pour cette activité
      </h2>
      <p className="m-0 text-encre-douce">
        Pars du déroulé conseillé : définir l'essentiel, publier, infos pratiques aux participant·es et à l'équipe, fin de journée, dépenses, clôture. Tu
        l'ajustes ensuite étape par étape.
      </p>
      {error && (
        <p role="alert" className="m-0 font-bold text-encre">
          {error}
        </p>
      )}
      <div className="flex flex-wrap items-end gap-3">
        <button
          type="button"
          onClick={() => launch(null)}
          aria-disabled={fill.isPending || undefined}
          className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}
        >
          Partir du workflow conseillé
        </button>
        {workflow.copier_depuis.length > 0 && (
          <div className="flex flex-wrap items-end gap-2">
            <SearchableList
              etiquette="ou copier celui de"
              visibleLabel={labelClass}
              inputId="copier-depuis"
              className="min-w-56"
              options={workflow.copier_depuis.map((s) => ({ valeur: String(s.id), libelle: s.nom }))}
              valeur={source}
              onChoose={setSource}
            />
            <button type="button" onClick={() => launch(Number(source))} aria-disabled={fill.isPending || undefined} className={smallButtonClass}>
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
  workflow: WorkflowOfType;
  ouvert: Open | null;
  ouvrir: (o: Open | null) => void;
  announce: (s: string) => void;
  focus: Focus;
  cible: (key: string) => (el: HTMLElement | null) => void;
};

function Phase({ phase, numero: number, workflow, ouvert: isOpen, ouvrir: open, announce, focus: focusOn, cible: target }: PropsPhase) {
  const n = phase.etapes.length;
  const move = useMoveStep(workflow.type.id);
  const newHere = isOpen !== null && "phase" in isOpen && isOpen.phase === phase.cle && isOpen.apres === undefined;
  const afterOpen = isOpen !== null && "phase" in isOpen && isOpen.phase === phase.cle ? isOpen.apres : undefined;

  const shift = (step: StepType, direction: "up" | "down", blocked: boolean) => {
    if (blocked || move.isPending) return;
    move.mutate(
      { id: step.id, sens: direction },
      {
        onSuccess: () => {
          announce(`« ${step.titre} » ${direction === "up" ? "monte" : "descend"} d'un cran.`);
          focusOn(`${direction === "up" ? "haut" : "bas"}-${step.id}`);
        },
        onError: () => announce("L'étape n'a pas bougé. Réessaie."),
      },
    );
  };

  return (
    <li data-testid={`phase-${phase.cle}`} className={`${cardClass} p-4 sm:p-5`}>
      <section aria-labelledby={`phase-${phase.cle}-titre`}>
        <div className="flex flex-wrap items-start gap-3">
          <span aria-hidden="true" className="grid h-7 w-7 flex-none place-items-center rounded-full bg-encre text-sm font-bold text-white">
            {number}
          </span>
          <div className="min-w-0 flex-1">
            <h2 id={`phase-${phase.cle}-titre`} className="m-0 text-lg font-black text-encre">
              {phase.libelle}
            </h2>
            <p className="m-0 text-sm text-texte-discret">{uppercase(phase.indice)}</p>
          </div>
          <span className="text-sm text-texte-discret">{n === 0 ? "aucune étape" : plural(n, "étape", "étapes")}</span>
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
              {isOpen && "id" in isOpen && isOpen.id === e.id ? (
                <li>
                  <StepForm
                    workflow={workflow}
                    etape={e}
                    phase={phase.cle}
                    fermer={(key) => {
                      open(null);
                      focusOn(key ?? `modifier-${e.id}`);
                    }}
                    announce={announce}
                  />
                </li>
              ) : (
                <Step
                  etape={e}
                  premier={i === 0}
                  dernier={i === n - 1}
                  busy={move.isPending}
                  modifier={() => open({ id: e.id })}
                  move={shift}
                  cible={target}
                />
              )}
              {afterOpen === e.id ? (
                <li>
                  <StepForm
                    workflow={workflow}
                    etape={null}
                    phase={phase.cle}
                    apres={e.id}
                    fermer={(key) => {
                      open(null);
                      focusOn(key ?? `inserer-${e.id}`);
                    }}
                    announce={announce}
                  />
                </li>
              ) : (
                <li className="flex justify-center">
                  <button
                    ref={target(`inserer-${e.id}`)}
                    type="button"
                    onClick={() => open({ phase: phase.cle, apres: e.id })}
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
            <Automatic key={d.cle} typeId={workflow.type.id} email={d} announce={announce} cible={target} />
          ))}
        </ul>

        {newHere ? (
          <div className="mt-2">
            <StepForm
              workflow={workflow}
              etape={null}
              phase={phase.cle}
              fermer={(key) => {
                open(null);
                focusOn(key ?? `ajouter-${phase.cle}`);
              }}
              announce={announce}
            />
          </div>
        ) : (
          <button
            ref={target(`ajouter-${phase.cle}`)}
            type="button"
            onClick={() => open({ phase: phase.cle })}
            aria-label={`Ajouter une étape à la phase ${phase.libelle}`}
            className={`${smallButtonClass} mt-2 w-full border-dashed text-encre-douce`}
          >
            + Ajouter une étape
          </button>
        )}
      </section>
    </li>
  );
}

type StepProps = {
  etape: StepType;
  premier: boolean;
  dernier: boolean;
  busy: boolean;
  modifier: () => void;
  move: (e: StepType, direction: "up" | "down", blocked: boolean) => void;
  cible: (key: string) => (el: HTMLElement | null) => void;
};

function Step({ etape: step, premier: first, dernier: last, busy, modifier: edit, move: shift, cible: target }: StepProps) {
  const unknowns = [...new Set(step.actions.flatMap((a) => a.variables_inconnues))];
  return (
    <li data-testid="etape" className="rounded-xl border border-encre/10 p-3">
      <div className="flex flex-wrap items-start gap-x-3 gap-y-1">
        <h3 className="m-0 min-w-0 flex-1 break-words pt-2 text-base font-bold text-encre">{step.titre}</h3>
        <span className="mt-2 flex-none rounded-full border border-encre/10 bg-fond-vide px-2 py-0.5 text-xs font-bold tabular-nums text-encre">
          {step.moment}
        </span>
      </div>
      <p className="m-0 text-sm text-texte-discret">{uppercase(step.moment_phrase)}</p>
      {step.actions.length > 0 && (
        <ul className="m-0 mt-2 flex list-none flex-wrap gap-1.5 p-0">
          {step.actions.map((a) => (
            <li key={a.id} className={`inline-flex max-w-full items-center gap-1 break-words rounded-md px-1.5 py-0.5 text-xs ${BULLETS[a.genre] ?? BULLETS.task}`}>
              <span className="font-bold">{a.genre_libelle}</span>
              <span>· {a.titre}</span>
            </li>
          ))}
        </ul>
      )}
      {unknowns.length > 0 && (
        <p className="m-0 mt-2 text-sm font-bold text-encre">
          Variable inconnue : {unknowns.map((v) => `{${v}}`).join(", ")}. Elle partirait telle quelle dans l'email.
        </p>
      )}
      <div className="mt-2 flex flex-wrap gap-2">
        <button ref={target(`modifier-${step.id}`)} type="button" onClick={edit} aria-label={`Modifier « ${step.titre} »`} className={smallButtonClass}>
          Modifier
        </button>
        <button
          ref={target(`haut-${step.id}`)}
          type="button"
          onClick={() => shift(step, "up", first)}
          aria-disabled={first || busy || undefined}
          aria-label={`Monter « ${step.titre} »`}
          className={smallButtonClass}
        >
          <span aria-hidden="true">↑</span>
        </button>
        <button
          ref={target(`bas-${step.id}`)}
          type="button"
          onClick={() => shift(step, "down", last)}
          aria-disabled={last || busy || undefined}
          aria-label={`Descendre « ${step.titre} »`}
          className={smallButtonClass}
        >
          <span aria-hidden="true">↓</span>
        </button>
      </div>
    </li>
  );
}

function Automatic({
  typeId,
  email,
  announce,
  cible: target,
}: {
  typeId: number;
  email: AlreadyInPlace;
  announce: (s: string) => void;
  cible: (key: string) => (el: HTMLElement | null) => void;
}) {
  const toggle = useAlreadyEmailInPlace(typeId);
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
        ref={target(`interrupteur-${email.cle}`)}
        type="button"
        aria-pressed={email.actif}
        aria-disabled={toggle.isPending || undefined}
        onClick={() => {
          if (toggle.isPending) return;
          toggle.mutate(
            { cle: email.cle, actif: !email.actif },
            {
              onSuccess: () => announce(`« ${email.libelle} » est ${email.actif ? "désactivé" : "activé"} pour ce type.`),
              onError: () => announce("Le réglage n'a pas changé. Réessaie."),
            },
          );
        }}
        className={`${smallButtonClass} mt-2 gap-1.5`}
      >
        <span aria-hidden="true" className={`h-2 w-2 rounded-full ${email.actif ? "bg-vert-action" : "bg-piste-switch"}`} />
        <span className={email.actif ? "text-ton-succes" : "text-encre-douce"}>{email.actif ? "Activé" : "Désactivé"}</span>
        <span className="sr-only">{`, ${email.libelle}`}</span>
      </button>
    </li>
  );
}

// ── Le formulaire d'une étape ───────────────────────────────────────────────

type InputAction = {
  cle: number;
  id?: number;
  removed: boolean;
  genre: Kind;
  titre: string;
  role: string;
  echeance: string;
  verification: string;
  destinataires: string[];
  objet: string;
  message: string;
  // Un message que l'éditeur ne sait pas garder (une vidéo ou un cadre intégré) : lu ici, laissé tel quel.
  frozenMessage: boolean;
  envoi: string;
  rattrapage: boolean;
  duration: string;
};

let counter = 0;
const newKey = () => ++counter;

const emptyAction = (kind: Kind): InputAction => ({
  cle: newKey(),
  removed: false,
  genre: kind,
  titre: "",
  role: "",
  echeance: "",
  verification: "",
  destinataires: kind === "email" ? ["participants"] : [],
  objet: "",
  message: "",
  frozenMessage: false,
  envoi: "auto",
  rattrapage: false,
  duration: kind === "event" ? "60" : "",
});

const fromApi = (a: ActionWorkflow): InputAction => ({
  cle: newKey(),
  id: a.id,
  removed: false,
  genre: a.genre,
  titre: a.titre,
  role: a.role ?? "",
  echeance: a.echeance_jours === null ? "" : String(a.echeance_jours),
  verification: a.verification ?? "",
  destinataires: a.destinataires,
  objet: a.objet,
  message: a.message_source_html ?? a.message,
  frozenMessage: a.message_editable === undefined ? !keepableBody(a.message) : !a.message_editable,
  envoi: a.envoi || "auto",
  rattrapage: a.rattrapage,
  duration: a.duree_minutes === null ? "" : String(a.duree_minutes),
});

const numberValue = (s: string) => (s.trim() === "" ? null : Number(s));

function toApi(a: InputAction, position: number): WrittenAction {
  if (a.removed) return { id: a.id, _destroy: true, kind: a.genre, position, title: a.titre };
  const shared = { ...(a.id ? { id: a.id } : {}), kind: a.genre, position, title: a.titre };
  if (a.genre === "task") return { ...shared, assignee_role: a.role, due_offset_days: numberValue(a.echeance), auto_check: a.verification };
  if (a.genre === "email")
    return {
      ...shared,
      recipients: a.destinataires,
      subject: a.objet,
      ...(a.frozenMessage ? {} : { body: a.message }),
      send_mode: a.envoi,
      catch_up: a.rattrapage,
    };
  return { ...shared, duration_minutes: numberValue(a.duration) };
}

type FormProps = {
  workflow: WorkflowOfType;
  etape: StepType | null;
  phase: string;
  // L'étape d'avant, quand la neuve s'insère juste après elle.
  apres?: number;
  fermer: (focusKey?: string) => void;
  announce: (s: string) => void;
};

function StepForm({ workflow, etape: step, phase: phaseDeparture, apres: after, fermer: close, announce }: FormProps) {
  const o = workflow.options;
  const typeId = workflow.type.id;
  const [title, setTitle] = useState(step?.titre ?? "");
  const [phase, setPhase] = useState(step?.phase ?? phaseDeparture);
  const [days, setDays] = useState(String(Math.abs(step?.decalage ?? 0)));
  const [direction, setDirection] = useState((step?.decalage ?? 0) < 0 ? "before" : "after");
  const [anchor, setAnchor] = useState(step?.ancre ?? o.ancres_par_phase[phaseDeparture] ?? "created");
  const [hour, setHour] = useState(step?.heure ?? "09:00");
  const [actions, setActions] = useState<InputAction[]>(() => (step ? step.actions.map(fromApi) : [emptyAction("task")]));
  const [errors, setErrors] = useState<string[]>([]);
  const [titleError, setTitleError] = useState(false);
  const [removal, setRemoval] = useState("");
  const [confirm, setConfirm] = useState(false);
  const save = useSaveStep(typeId);
  const remove = useDeleteStep(typeId);
  const zoneActions = useRef<HTMLDivElement>(null);
  const taskAddition = useRef<HTMLButtonElement>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const confirmationTitle = useRef<HTMLHeadingElement>(null);
  const prefix = step ? `etape-${step.id}` : `etape-neuve-${phaseDeparture}${after ? `-apres-${after}` : ""}`;

  useEffect(() => {
    titleField.current?.focus();
  }, []);

  const update = (key: number, fields: Partial<InputAction>) => setActions((list) => list.map((a) => (a.cle === key ? { ...a, ...fields } : a)));
  const visible = actions.filter((a) => !a.removed);

  const send = (ev: FormEvent) => {
    ev.preventDefault();
    if (save.isPending) return;
    setErrors([]);
    if (!title.trim()) {
      setTitleError(true);
      titleField.current?.focus();
      return;
    }
    const offset = (direction === "before" ? -1 : 1) * Math.abs(Number(days) || 0);
    const written = actions.filter((a) => a.id || !a.removed).map((a, i) => toApi(a, i));
    save.mutate(
      {
        id: step?.id ?? null,
        etape: {
          title: title,
          phase,
          anchor: anchor,
          offset_days: offset,
          at_time: hour,
          actions: written,
          ...(!step && after ? { insert_after_id: after } : {}),
        },
      },
      {
        onSuccess: (r) => {
          announce(step ? "Étape enregistrée." : "Étape ajoutée.");
          close(`modifier-${step?.id ?? r.step.id}`);
        },
        onError: (e) => {
          const messages = e instanceof ApiError ? (e.details as { error?: { messages?: string[] } }).error?.messages : undefined;
          setErrors(messages?.length ? [...new Set(messages)] : ["L'étape n'est pas enregistrée. Réessaie."]);
        },
      },
    );
  };

  const deleteStep = () => {
    if (!step || remove.isPending) return;
    remove.mutate(step.id, {
      onSuccess: () => {
        announce("Étape supprimée.");
        close(`ajouter-${step.phase}`);
      },
      onError: () => setErrors(["L'étape n'a pas été supprimée. Réessaie."]),
    });
  };

  const add = (kind: Kind) => {
    setActions((list) => [...list, emptyAction(kind)]);
    window.requestAnimationFrame(() => zoneActions.current?.querySelector<HTMLElement>("[data-action]:last-of-type input")?.focus());
  };

  const kindName = (g: Kind) => o.genres.find((x) => x.cle === g)?.libelle ?? g;
  const visibleByKey = new Map(visible.map((a, i) => [a.cle, i + 1]));

  return (
    <form
      onSubmit={send}
      noValidate
      aria-label={step ? `Étape « ${step.titre} »` : "Nouvelle étape"}
      className="flex flex-col gap-4 rounded-xl border-2 border-prune bg-white p-3 sm:p-4"
    >
      <h3 className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">{step ? "Étape" : "Nouvelle étape"}</h3>
      <Field id={`${prefix}-titre`} label="Nom de l'étape">
        <input
          ref={titleField}
          id={`${prefix}-titre`}
          required
          aria-required="true"
          aria-invalid={titleError || undefined}
          aria-describedby={titleError ? `${prefix}-titre-erreur` : undefined}
          maxLength={120}
          value={title}
          onChange={(e) => {
            setTitle(e.target.value);
            if (e.target.value.trim()) setTitleError(false);
          }}
          className={fieldClass}
        />
        {titleError && (
          <p id={`${prefix}-titre-erreur`} className="m-0 text-sm font-bold text-alerte">
            Le nom de l'étape est obligatoire.
          </p>
        )}
      </Field>
      <Field id={`${prefix}-phase`} label="Phase">
        <select id={`${prefix}-phase`} value={phase} onChange={(e) => setPhase(e.target.value)} className={fieldClass}>
          {o.phases.map((p) => (
            <option key={p.cle} value={p.cle}>
              {p.libelle}
            </option>
          ))}
        </select>
      </Field>

      <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0">
        <legend className={`${labelClass} mb-1 p-0`}>Moment</legend>
        <p id={`${prefix}-moment-aide`} className={helpClass}>
          Les dates se calculent pour chaque session à partir de ses séances. Un module, c'est une suite de journées qui se suivent.
        </p>
        <div className="grid grid-cols-2 gap-2 sm:grid-cols-[6rem_minmax(0,1fr)_7rem]">
          <Field id={`${prefix}-jours`} label="Jours">
            <input
              id={`${prefix}-jours`}
              type="number"
              inputMode="numeric"
              min={0}
              max={365}
              value={days}
              onChange={(e) => setDays(e.target.value)}
              className={fieldClass}
            />
          </Field>
          <Field id={`${prefix}-sens`} label="Avant, après">
            <select id={`${prefix}-sens`} value={direction} onChange={(e) => setDirection(e.target.value)} className={fieldClass}>
              <option value="before">avant</option>
              <option value="after">après</option>
            </select>
          </Field>
          <Field id={`${prefix}-heure`} label="Heure">
            <input id={`${prefix}-heure`} type="time" value={hour} onChange={(e) => setHour(e.target.value)} className={fieldClass} />
          </Field>
        </div>
        <Field id={`${prefix}-ancre`} label="Repère">
          <select id={`${prefix}-ancre`} value={anchor} onChange={(e) => setAnchor(e.target.value)} className={fieldClass}>
            {o.ancres.map((a) => (
              <option key={a.cle} value={a.cle}>
                {a.libelle}
              </option>
            ))}
          </select>
        </Field>
      </fieldset>

      <section aria-labelledby={`${prefix}-cree`} className="flex flex-col gap-3">
        <h4 id={`${prefix}-cree`} className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">
          Ce que l'étape crée
        </h4>
        <div ref={zoneActions} className="flex flex-col gap-3">
          {visible.map((a) => (
            <ActionBlock
              key={a.cle}
              action={a}
              numero={visibleByKey.get(a.cle)!}
              kindName={kindName(a.genre)}
              prefix={`${prefix}-action-${a.cle}`}
              workflow={workflow}
              update={(fields) => update(a.cle, fields)}
              retirer={() => {
                if (a.id) update(a.cle, { removed: true });
                else setActions((list) => list.filter((x) => x.cle !== a.cle));
                setRemoval(a.genre === "task" ? "Tâche retirée." : a.genre === "email" ? "Email retiré." : "Événement retiré.");
                taskAddition.current?.focus();
              }}
            />
          ))}
        </div>
        <p role="status" className="sr-only">
          {removal}
        </p>
        <div className="flex flex-wrap gap-2">
          {o.genres.map((g) => (
            <button
              key={g.cle}
              ref={g.cle === "task" ? taskAddition : undefined}
              type="button"
              onClick={() => {
                setRemoval("");
                add(g.cle as Kind);
              }}
              className={`${smallButtonClass} border-dashed`}
            >
              + {g.libelle}
            </button>
          ))}
        </div>
      </section>

      {errors.length > 0 && (
        <div role="alert" className="rounded-xl border border-alerte/30 bg-tuile-rose p-3 text-ton-erreur">
          <p className="m-0 font-bold">L'étape n'est pas enregistrée.</p>
          <ul className="mb-0 mt-1 pl-5">
            {errors.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <div className="flex flex-wrap items-center gap-3 border-t border-encre/10 pt-3">
        <button type="submit" aria-disabled={save.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {save.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={() => close()} className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}>
          Annuler
        </button>
        {step && !confirm && (
          <button
            type="button"
            onClick={() => {
              setConfirm(true);
              window.requestAnimationFrame(() => confirmationTitle.current?.focus());
            }}
            className={`${smallButtonClass.replace("border border-encre/20", "border-2 border-alerte bg-white").replace("text-encre", "text-alerte")} ml-auto`}
          >
            Supprimer l'étape
          </button>
        )}
      </div>

      {step && confirm && (
        <section aria-labelledby={`${prefix}-confirmer`} className="rounded-xl border border-alerte/30 bg-tuile-rose p-3">
          <h4 id={`${prefix}-confirmer`} ref={confirmationTitle} tabIndex={-1} className="m-0 break-words text-base font-black text-encre focus:outline-none">
            Supprimer « {step.titre} » ?
          </h4>
          <p className="mb-3 mt-1 text-encre">
            {step.actions.length === 0
              ? "L'étape n'a rien à créer. Elle disparaît du workflow de l'activité."
              : step.actions.length === 1
                ? "Sa tâche, son email ou son événement disparaît avec elle, pour les sessions à venir."
                : `Les ${step.actions.length} choses qu'elle crée disparaissent avec elle, pour les sessions à venir.`}
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              onClick={deleteStep}
              aria-disabled={remove.isPending || undefined}
              className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}
            >
              {remove.isPending ? "Suppression…" : "Supprimer l'étape"}
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirm(false);
                window.requestAnimationFrame(() => titleField.current?.focus());
              }}
              className={smallButtonClass}
            >
              Garder l'étape
            </button>
          </div>
        </section>
      )}
    </form>
  );
}

function Field({ id, label, indice: index, children }: { id: string; label: string; indice?: string; children: ReactNode }) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={id} className={labelClass}>
        {label}
      </label>
      {children}
      {index && (
        <p id={`${id}-aide`} className={helpClass}>
          {index}
        </p>
      )}
    </div>
  );
}

type PropsAction = {
  action: InputAction;
  numero: number;
  kindName: string;
  prefix: string;
  workflow: WorkflowOfType;
  update: (fields: Partial<InputAction>) => void;
  retirer: () => void;
};

function ActionBlock({ action: a, numero: number, kindName, prefix, workflow, update, retirer: remove }: PropsAction) {
  const o = workflow.options;
  const unknowns = a.genre === "email" ? [...new Set(quotedVariable(`${a.objet} ${a.message}`).filter((v) => !o.variables.includes(v)))] : [];
  const titleLabel = a.genre === "task" ? "Tâche à faire" : a.genre === "email" ? "Nom de l'email" : "Titre de l'événement";
  return (
    <div data-action className="flex flex-col gap-3 rounded-xl border border-encre/10 p-3" aria-label={`${kindName} ${number}`} role="group">
      <div className="flex items-center gap-2">
        <span className={`rounded-md px-2 py-0.5 text-sm font-bold ${BULLETS[a.genre]}`}>{kindName}</span>
        <span className="flex-1" />
        <button type="button" onClick={remove} aria-label={`Retirer : ${kindName.toLowerCase()} ${a.titre.trim() || number}`} className={smallButtonClass}>
          Retirer
        </button>
      </div>
      <Field id={`${prefix}-titre`} label={titleLabel}>
        <input id={`${prefix}-titre`} value={a.titre} onChange={(e) => update({ titre: e.target.value })} className={fieldClass} />
      </Field>

      {a.genre === "task" && (
        <>
          <Field id={`${prefix}-role`} label="Assignée à">
            <select id={`${prefix}-role`} value={a.role} onChange={(e) => update({ role: e.target.value })} className={fieldClass}>
              <option value="">Personne en particulier</option>
              {o.roles.map((r) => (
                <option key={r.cle} value={r.cle}>
                  {r.libelle}
                </option>
              ))}
            </select>
          </Field>
          <Field id={`${prefix}-echeance`} label="Échéance (jours)" indice="Après le moment de l'étape. 0 : le jour même.">
            <input
              id={`${prefix}-echeance`}
              type="number"
              inputMode="numeric"
              min={0}
              max={365}
              value={a.echeance}
              onChange={(e) => update({ echeance: e.target.value })}
              aria-describedby={`${prefix}-echeance-aide`}
              className={fieldClass}
            />
          </Field>
          <Field id={`${prefix}-verification`} label="Se coche toute seule quand" indice="La tâche se coche dès que la donnée existe dans la session.">
            <select
              id={`${prefix}-verification`}
              value={a.verification}
              onChange={(e) => update({ verification: e.target.value })}
              aria-describedby={`${prefix}-verification-aide`}
              className={fieldClass}
            >
              <option value="">Jamais : on la coche à la main</option>
              {o.verifications.map((v) => (
                <option key={v.cle} value={v.cle}>
                  {v.libelle}
                </option>
              ))}
            </select>
          </Field>
        </>
      )}

      {a.genre === "email" && (
        <>
          <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0">
            <legend className={`${labelClass} mb-1 p-0`}>Destinataires</legend>
            <div className="flex flex-wrap gap-x-5">
              {o.destinataires.map((d) => (
                <label key={d.cle} htmlFor={`${prefix}-dest-${d.cle}`} className="inline-flex min-h-11 cursor-pointer items-center gap-3 text-[15px]">
                  <input
                    id={`${prefix}-dest-${d.cle}`}
                    type="checkbox"
                    checked={a.destinataires.includes(d.cle)}
                    onChange={(e) => update({ destinataires: e.target.checked ? [...a.destinataires, d.cle] : a.destinataires.filter((x) => x !== d.cle) })}
                    className={`h-5 w-5 flex-none accent-prune ${focus}`}
                  />
                  {d.libelle}
                </label>
              ))}
            </div>
          </fieldset>
          <p className={helpClass}>Envoyé depuis formations@semisto.org. Les réponses y arrivent.</p>
          <Field id={`${prefix}-objet`} label="Objet">
            <input id={`${prefix}-objet`} value={a.objet} onChange={(e) => update({ objet: e.target.value })} className={fieldClass} />
          </Field>
          <div className="flex flex-col gap-1">
            <span id={`${prefix}-message-label`} className={labelClass}>
              Message
            </span>
            {a.frozenMessage ? (
              <>
                <div
                  role="group"
                  aria-labelledby={`${prefix}-message-label`}
                  className="break-words rounded-xl border border-encre/10 bg-fond-vide/60 px-3 py-2 text-[15px] text-encre"
                  dangerouslySetInnerHTML={{ __html: sanitize(a.message, true) }}
                />
                <p className={helpClass}>Ce message porte un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : il reste tel quel.</p>
              </>
            ) : (
              <div className="rounded-xl border border-encre/20 bg-white">
                <DocumentEditor
                  id={`${prefix}-message`}
                  label="Message"
                  labelledBy={`${prefix}-message-label`}
                  initial={a.message}
                  describedBy={`${prefix}-variables`}
                  upload={(f) => sendFile(f, { hubId: null })}
                  onChange={(html) => update({ message: html })}
                />
              </div>
            )}
            <p id={`${prefix}-variables`} className={helpClass}>
              Variables : {o.variables.map((v) => `{${v}}`).join(" ")}
            </p>
          </div>
          <p aria-live="polite" className="m-0 text-sm font-bold text-encre">
            {unknowns.length > 0 ? `Variable inconnue : ${unknowns.map((v) => `{${v}}`).join(", ")}. Elle partirait telle quelle dans l'email.` : ""}
          </p>
          <Field id={`${prefix}-envoi`} label="Envoi">
            <select id={`${prefix}-envoi`} value={a.envoi} onChange={(e) => update({ envoi: e.target.value })} className={fieldClass}>
              {o.envois.map((m) => (
                <option key={m.cle} value={m.cle}>
                  {m.libelle}
                </option>
              ))}
            </select>
          </Field>
          <label htmlFor={`${prefix}-rattrapage`} className="inline-flex min-h-11 cursor-pointer items-center gap-3 text-[15px]">
            <input
              id={`${prefix}-rattrapage`}
              type="checkbox"
              checked={a.rattrapage}
              onChange={(e) => update({ rattrapage: e.target.checked })}
              className={`h-5 w-5 flex-none accent-prune ${focus}`}
            />
            L'envoyer aussi aux inscrit·es arrivé·es après l'envoi
          </label>
        </>
      )}

      {a.genre === "event" && (
        <>
          <Field id={`${prefix}-duree`} label="Durée (minutes)">
            <input
              id={`${prefix}-duree`}
              type="number"
              inputMode="numeric"
              min={15}
              max={1440}
              step={15}
              value={a.duration}
              onChange={(e) => update({ duration: e.target.value })}
              className={fieldClass}
            />
          </Field>
          <p className={helpClass}>Posé dans le calendrier du QG Academy, au moment de l'étape, avec le nom de la session.</p>
        </>
      )}
    </div>
  );
}

// ── Qui fait quoi ───────────────────────────────────────────────────────────

function Roles({ workflow, announce }: { workflow: WorkflowOfType; announce: (s: string) => void }) {
  const [choice, setChoice] = useState<Record<string, string>>(() => Object.fromEntries(workflow.roles.map((r) => [r.cle, r.choisi ? String(r.choisi) : ""])));
  const [error, setError] = useState("");
  const save = useRolesWorkflow(workflow.type.id);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    setError("");
    save.mutate(Object.fromEntries(Object.entries(choice).map(([k, v]) => [k, v === "" ? "" : Number(v)])), {
      onSuccess: () => announce("Les rôles sont enregistrés."),
      onError: () => setError("Les rôles ne sont pas enregistrés. Réessaie."),
    });
  };
  return (
    <section aria-labelledby="roles-titre" className={`${cardClass} flex max-w-3xl flex-col gap-3 p-4 sm:p-6`}>
      <h2 id="roles-titre" className="m-0 text-lg font-black text-encre">
        Qui fait quoi
      </h2>
      <p className={helpClass}>
        Les tâches du workflow vont à la personne qui tient le rôle. Chaque session peut changer ce choix dans son onglet « Workflow ». Les animateur·rices
        n'ont pas de compte : sans personne choisie, leurs tâches vont à la coordination.
      </p>
      <form onSubmit={send} className="flex flex-col gap-3">
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          {workflow.roles.map((r) => (
            <SearchableList
              key={r.cle}
              etiquette={r.libelle}
              visibleLabel={labelClass}
              inputId={`role-${r.cle}`}
              options={[{ valeur: "", libelle: r.vide }, ...workflow.personnes.map((p) => ({ valeur: String(p.id), libelle: p.nom }))]}
              valeur={choice[r.cle] ?? ""}
              onChoose={(v) => setChoice({ ...choice, [r.cle]: v })}
            />
          ))}
        </div>
        {error && (
          <p role="alert" className="m-0 font-bold text-encre">
            {error}
          </p>
        )}
        <button
          type="submit"
          aria-disabled={save.isPending || undefined}
          className={`${buttonClass} self-start bg-encre text-white aria-disabled:opacity-60`}
        >
          {save.isPending ? "Enregistrement…" : "Enregistrer les rôles"}
        </button>
      </form>
    </section>
  );
}
