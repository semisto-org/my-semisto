import { useEffect, useId, useMemo, useRef, useState } from "react";
import { Breadcrumb } from "../ui/Navigation";
import { Link, useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../api/client";
import { useCreateFromTemplate, useCreateProject, useNewProjectForm, type NewProjectForm } from "../api/newProject";
import { useAnnouncer } from "../lib/announce";
import { help as helpClass, button as buttonClass, card as cardClass, field as fieldClass, label as labelClass, focus, subtleLink as subtleLinkClass, useAlert } from "./project/editing";

// « Nouveau projet », d'après la v1 : le formulaire `projects/new` (nom, type,
// timesheets, outils à activer) et « Créer depuis un template » de la liste
// des projets (un modèle actif du hub, le nom du nouveau projet). Pas de
// description à la création : elle se renseigne ensuite, comme en v1.
// Le projet naît dans le hub courant ; je le dis quand j'en ai plusieurs.

const fieldErrorClass = "m-0 text-sm font-bold text-alerte";
const BACK = "/projects";

const flat = (s: string) => s.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

type Mode = "vierge" | "modele";

const positifInteger = (v: string | null) => {
  const n = Number(v);
  return Number.isInteger(n) && n > 0 ? n : null;
};

// L'adresse peut déjà décider : `hub` (où naît le projet), `type` (le type du formulaire : « Nouveau
// jardin-forêt » depuis Conceptio, `projects#new?kind=` en v1) et `modele` (« créer à partir d'un
// modèle » de la liste des projets). Un type ou un modèle inconnu du hub retombe sur le défaut.
export function NewProject() {
  const [params] = useSearchParams();
  const hubId = positifInteger(params.get("hub"));
  const query = useNewProjectForm(hubId);
  const h1 = useRef<HTMLHeadingElement>(null);
  // Arriver sur l'écran pose le focus sur son titre (navigation dans l'app).
  useEffect(() => h1.current?.focus(), []);
  const f = query.data;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <Breadcrumb items={[{ label: "Projets", to: BACK }, { label: "Nouveau projet" }]} />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre focus:outline-none">
        Nouveau projet
      </h1>
      {f ? (
        <Form f={f} requestType={params.get("type")} requestTemplate={positifInteger(params.get("template"))} />
      ) : query.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void query.refetch().finally(() => h1.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement du formulaire…
        </p>
      )}
    </div>
  );
}

function Form({ f, requestType, requestTemplate }: { f: NewProjectForm; requestType: string | null; requestTemplate: number | null }) {
  const ids = useId();
  const knownTemplate = requestTemplate !== null && f.templates.some((m) => m.id === requestTemplate);
  const [mode, setMode] = useState<Mode>(knownTemplate ? "modele" : "vierge");
  const withTemplates = f.templates.length > 0;

  return (
    <>
      {f.several_hubs && (
        <p className="m-0 text-encre-douce">
          Le projet sera créé dans le hub <strong className="[overflow-wrap:anywhere]">{f.hub.name}</strong>.
        </p>
      )}
      {withTemplates && (
        <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
          <legend className={`${labelClass} mb-2`}>Partir de</legend>
          <div className="flex flex-wrap gap-2">
            {(
              [
                ["vierge", "Un projet vierge"],
                ["modele", "Un modèle du hub"],
              ] as [Mode, string][]
            ).map(([m, label]) => (
              <label
                key={m}
                className={`inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-lg border px-3 text-[15px] font-bold has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${mode === m ? "border-prune bg-tuile-lavande text-encre" : "border-encre/14 bg-white text-encre"}`}
              >
                <input type="radio" name={`${ids}-mode`} value={m} checked={mode === m} onChange={() => setMode(m)} className="h-5 w-5 accent-prune" />
                {label}
              </label>
            ))}
          </div>
        </fieldset>
      )}
      {mode === "vierge" || !withTemplates ? <BlankProject f={f} requestType={requestType} /> : <FromATemplate f={f} requestTemplate={knownTemplate ? requestTemplate : null} />}
    </>
  );
}

// Les erreurs du serveur, dites dans la langue de l'écran.
const refusal = (e: unknown, defaultValue: string) => {
  if (!(e instanceof ApiError)) return defaultValue;
  if (e.code === "not_found") return "Ce modèle n'existe plus dans ce hub. Recharge la page pour revoir la liste.";
  if (e.code === "insufficient_scope" || e.code === "forbidden") return "Tu n'as pas accès aux projets de ce hub.";
  const messages = (e.details as { error?: { messages?: string[] } }).error?.messages;
  return messages?.length ? `${defaultValue} ${messages.join(" ")}` : defaultValue;
};

function BlankProject({ f, requestType }: { f: NewProjectForm; requestType: string | null }) {
  const ids = useId();
  const navigate = useNavigate();
  const create = useCreateProject();
  const nameField = useRef<HTMLInputElement>(null);
  const [name, setName] = useState("");
  const departureType = requestType && f.types.some((t) => t.value === requestType) ? requestType : f.default_type;
  const [type, setType] = useState(departureType);
  // La case suit le type tant qu'on n'y a pas touché (un design naît pointable).
  const [timesheets, setTimesheets] = useState(f.types_with_timesheets.includes(departureType));
  const [touchedCheckbox, setTouchedCheckbox] = useState(false);
  const [tools, setTools] = useState<string[]>(() => f.tools.map((o) => o.kind));
  const [nameError, setNameError] = useState<string | null>(null);
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const busy = create.isPending;

  // Le focus va au champ refusé, une fois par tentative.
  useEffect(() => {
    if (nErrors > 0) nameField.current?.focus();
  }, [nErrors]);

  const chooseType = (t: string) => {
    setType(t);
    if (!touchedCheckbox) setTimesheets(f.types_with_timesheets.includes(t));
  };

  const send = () => {
    if (busy) return;
    setAlert(null);
    if (!name.trim()) {
      setNameError("Donne un nom à ton projet.");
      setNErrors((n) => n + 1);
      return;
    }
    setNameError(null);
    create.mutate(
      { hubId: f.hub.id, name: name.trim(), kind: type, time_tracking_enabled: timesheets, tools: [...tools, ...f.always_tools] },
      {
        onSuccess: (r) => navigate(`/projects/${r.project.id}`, { state: { announcement: "Projet créé." } }),
        onError: (e) => setAlert(refusal(e, "Le projet n'a pas pu être créé. Ta saisie est gardée.")),
      },
    );
  };

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        send();
      }}
      className={`${cardClass} flex flex-col gap-5`}
    >
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className={labelClass}>
          Nom
        </label>
        <input
          ref={nameField}
          id={`${ids}-nom`}
          type="text"
          value={name}
          onChange={(e) => setName(e.target.value)}
          readOnly={busy}
          aria-invalid={nameError ? true : undefined}
          aria-describedby={nameError ? `${ids}-nom-erreur` : undefined}
          className={fieldClass}
        />
        {nameError && (
          <p key={nErrors} id={`${ids}-nom-erreur`} role="alert" className={fieldErrorClass}>
            {nameError}
          </p>
        )}
      </div>

      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-type`} className={labelClass}>
          Type
        </label>
        <select id={`${ids}-type`} value={type} onChange={(e) => chooseType(e.target.value)} className={fieldClass}>
          {f.types.map((t) => (
            <option key={t.value} value={t.value}>
              {t.label}
            </option>
          ))}
        </select>
        <p className={helpClass}>Une formation se crée depuis Academy.</p>
      </div>

      <label className="flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-encre">
        <input
          type="checkbox"
          checked={timesheets}
          onChange={(e) => (setTimesheets(e.target.checked), setTouchedCheckbox(true))}
          className={`h-5 w-5 flex-none accent-prune ${focus}`}
        />
        Ce projet doit avoir des timesheets
      </label>

      {f.tools.length > 0 && (
        <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
          <legend className={`${labelClass} mb-2`}>Outils à activer</legend>
          <div className="grid grid-cols-1 gap-2 min-[400px]:grid-cols-2 sm:grid-cols-3">
            {f.tools.map((o) => (
              <label
                key={o.kind}
                className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg border border-encre/14 bg-white px-3 text-[15px] text-encre has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune hover:bg-survol-liste"
              >
                <input
                  type="checkbox"
                  checked={tools.includes(o.kind)}
                  onChange={(e) => setTools((s) => (e.target.checked ? [...s, o.kind] : s.filter((k) => k !== o.kind)))}
                  className="h-5 w-5 flex-none accent-prune"
                />
                <span className="min-w-0 [overflow-wrap:anywhere]">{o.label}</span>
              </label>
            ))}
          </div>
          <p className={helpClass}>Le calendrier s'installe toujours. D'autres outils s'ajoutent ensuite depuis le projet.</p>
        </fieldset>
      )}

      {alert && (
        <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-alerte">
          {alert}
        </p>
      )}

      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {busy ? "Création…" : "Créer le projet"}
        </button>
        <Link to={BACK} className={subtleLinkClass}>
          Annuler
        </Link>
      </div>
    </form>
  );
}

function FromATemplate({ f, requestTemplate }: { f: NewProjectForm; requestTemplate: number | null }) {
  const ids = useId();
  const navigate = useNavigate();
  const create = useCreateFromTemplate();
  const searchField = useRef<HTMLInputElement>(null);
  const [search, setSearch] = useState("");
  const [chosen, setChosen] = useState<number | null>(requestTemplate);
  const [name, setName] = useState("");
  const [templateError, setTemplateError] = useState<string | null>(null);
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const [announcement, announce] = useAnnouncer();
  const busy = create.isPending;

  const reason = search.trim();
  const visible = useMemo(() => {
    const m = flat(reason);
    return f.templates.filter((x) => !m || flat(x.name).includes(m));
  }, [f.templates, reason]);
  const template = f.templates.find((x) => x.id === chosen) ?? null;

  // Pendant une recherche, le nombre trouvé est dit.
  useEffect(() => {
    if (!reason) return;
    announce(visible.length === 0 ? `Aucun modèle ne correspond à « ${reason} ».` : `${visible.length} modèle${visible.length > 1 ? "s" : ""}.`);
  }, [reason, visible.length, announce]);

  // Le focus va au premier modèle proposé (ou à la recherche), une fois par tentative.
  useEffect(() => {
    if (nErrors === 0) return;
    const first = document.querySelector<HTMLInputElement>(`input[name="${CSS.escape(`${ids}-modele`)}"]`);
    (first ?? searchField.current)?.focus();
  }, [nErrors, ids]);

  const send = () => {
    if (busy) return;
    setAlert(null);
    if (!template) {
      setTemplateError("Choisis le modèle dont partir.");
      setNErrors((n) => n + 1);
      return;
    }
    setTemplateError(null);
    create.mutate(
      { hubId: f.hub.id, template_id: template.id, name: name.trim() },
      {
        onSuccess: (r) => navigate(`/projects/${r.project.id}`, { state: { announcement: `Projet créé depuis le modèle « ${template.name} ».` } }),
        onError: (e) => setAlert(refusal(e, "Le projet n'a pas pu être créé. Ta saisie est gardée.")),
      },
    );
  };

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        send();
      }}
      className={`${cardClass} flex flex-col gap-5`}
    >
      <fieldset aria-describedby={templateError ? `${ids}-modele-erreur` : undefined} className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0">
        <legend className={`${labelClass} mb-2`}>Modèle</legend>
        <label className="flex flex-col gap-1">
          <span className="sr-only">Chercher un modèle</span>
          <input
            ref={searchField}
            type="search"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Chercher un modèle"
            className={fieldClass}
          />
        </label>
        <p role="status" className="sr-only">
          {announcement}
        </p>
        {visible.length === 0 ? (
          <p className="m-0 text-encre-douce">Aucun modèle ne correspond à « {reason} ».</p>
        ) : (
          <ul className="m-0 flex max-h-80 list-none flex-col gap-1 overflow-y-auto p-0.5">
            {visible.map((x) => (
              <li key={x.id}>
                <label
                  className={`flex min-h-11 cursor-pointer items-center gap-3 rounded-lg border px-3 text-[15px] has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${chosen === x.id ? "border-prune bg-tuile-lavande font-bold text-encre" : "border-encre/14 bg-white text-encre"}`}
                >
                  <input
                    type="radio"
                    name={`${ids}-modele`}
                    value={x.id}
                    checked={chosen === x.id}
                    onChange={() => (setChosen(x.id), setTemplateError(null))}
                    aria-invalid={templateError ? true : undefined}
                    aria-describedby={templateError ? `${ids}-modele-erreur` : undefined}
                    className="h-5 w-5 flex-none accent-prune"
                  />
                  <span className="min-w-0 [overflow-wrap:anywhere]">{x.name}</span>
                </label>
              </li>
            ))}
          </ul>
        )}
        {templateError && (
          <p key={nErrors} id={`${ids}-modele-erreur`} role="alert" className={fieldErrorClass}>
            {templateError}
          </p>
        )}
      </fieldset>

      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className={labelClass}>
          Nom du nouveau projet
        </label>
        <input
          id={`${ids}-nom`}
          type="text"
          value={name}
          onChange={(e) => setName(e.target.value)}
          readOnly={busy}
          aria-describedby={`${ids}-nom-aide`}
          className={fieldClass}
        />
        <p id={`${ids}-nom-aide`} className={helpClass}>
          {template ? `Laissé vide, il s'appellera « ${template.name} (copie) ».` : "Laissé vide, il prendra le nom du modèle suivi de « (copie) »."}
        </p>
      </div>

      {alert && (
        <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-alerte">
          {alert}
        </p>
      )}

      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={busy || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {busy ? "Création…" : "Créer depuis le modèle"}
        </button>
        <Link to={BACK} className={subtleLinkClass}>
          Annuler
        </Link>
      </div>
    </form>
  );
}
