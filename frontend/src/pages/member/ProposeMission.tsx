import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useIdeaForm, useProposeIdea, type IdeaForm } from "../../api/memberMissions";
import { useAlertText } from "../../lib/announce";
import { Failure, initialFailure, type RemindableQuery } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import type { EditorHandle } from "../messaging/RichEditor";
import { textOf } from "../messaging/rich";
import { SearchableList } from "../../ui/SearchableList";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { field as fieldClass, Body, label as labelClass } from "../project/editing";

// « Proposer une mission », d'après l'écran My Semisto
// (app/views/my_semisto/mission_proposals/new.html.erb) : un titre, l'idée, le
// chantier, la durée, et le hub quand on en a plusieurs. L'idée part en
// « Proposée » : les membres peuvent la soutenir, l'équipe du hub la valide.

export const memberCard = "min-w-0 rounded-2xl border border-encre/10 bg-white p-5 sm:p-6";
export const h1Title = "m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none";
export const fullButton =
  "inline-flex min-h-11 items-center rounded-full bg-encre px-5 text-sm font-semibold text-white hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune aria-disabled:opacity-60";
export const memberAlert = "m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur focus:outline-none";
const fieldErrorClass = "m-0 text-sm font-bold text-alerte";

// Les refus qui ne sont pas d'un champ : l'écran les dit à la place du formulaire.
export function Refusal({ query, quoi: what, testId, takeover }: { query: RemindableQuery & { error: unknown }; quoi: string; testId: string; takeover?: string }) {
  const refusal = query.error instanceof ApiError ? query.error : null;
  if (refusal?.code === "no_member") return <p className={`${memberCard} m-0 text-encre-douce`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>;
  if (refusal?.code === "not_a_member")
    return (
      <p className={`${memberCard} m-0 text-encre-douce`} data-testid={`${testId}-reserve`}>
        Les Food Forest Heroes sont réservés aux membres de l'association.
      </p>
    );
  if (refusal?.code === "impersonation_refused")
    return (
      <p className={`${memberCard} m-0 text-encre-douce`} data-testid={`${testId}-prise`}>
        {takeover ?? "Tu regardes My Semisto à la place d'un membre : fais ce geste en ton nom propre."}
      </p>
    );
  return <Failure quoi={what} query={query} testId={`${testId}-echec`} />;
}

export function ProposeMission() {
  const query = useIdeaForm();
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const failure = initialFailure(query);
  useFocusToArrival(d ? "proposer" : failure ? "echec" : null, h1);

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-4 pb-10" data-testid="proposal">
      <Breadcrumb items={[{ libelle: "Accueil", to: "/" }, { libelle: "Missions", to: "/member/missions" }, { libelle: "Proposer une mission" }]} />
      <header className="flex flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className={h1Title}>
          Proposer une mission
        </h1>
        {d && <p className="m-0 text-encre-douce">{d.intro}</p>}
      </header>
      {d ? (
        <Form d={d} />
      ) : failure ? (
        <Refusal query={query} quoi="le formulaire" testId="proposal" takeover="Tu regardes My Semisto à la place d'un membre : propose une mission en ton nom propre." />
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

type Field = "title" | "category" | "duration_kind" | "description";

function Form({ d }: { d: IdeaForm }) {
  const ids = useId();
  const navigate = useNavigate();
  const propose = useProposeIdea();
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const worksiteField = useRef<HTMLSelectElement>(null);
  const durationField = useRef<HTMLSelectElement>(null);
  const [title, setTitle] = useState("");
  const [hub, setHub] = useState(d.hubs[0]?.id ?? 0);
  const [worksite, setWorksite] = useState("");
  const [duration, setDuration] = useState(d.durations[0]?.cle ?? "one_off");
  const [error, setError] = useState<{ champ: Field; texte: string; n: number } | null>(null);
  const [alert, setAlert, nAlert] = useAlertText();
  const alertRef = useRef<HTMLParagraphElement>(null);

  // Un refus de champ : le champ prend le focus une fois l'erreur rendue.
  useEffect(() => {
    if (!error) return;
    const target = { title: titleField, category: worksiteField, duration_kind: durationField, description: null }[error.champ];
    if (target) target.current?.focus();
    else editor.current?.focus();
  }, [error]);
  useEffect(() => {
    if (alert) alertRef.current?.focus();
  }, [alert, nAlert]);

  const refuse = (field: Field, text: string) => setError((e) => ({ champ: field, texte: text, n: (e?.n ?? 0) + 1 }));
  const errorOf = (c: Field) => (error?.champ === c ? error.texte : undefined);
  const described = (c: Field) => (error?.champ === c ? `${ids}-${c}-erreur` : undefined);

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    if (propose.isPending) return;
    setAlert(null);
    if (!title.trim()) return refuse("title", "Donne un titre à ton idée.");
    setError(null);
    const html = editor.current?.html() ?? "";
    propose.mutate(
      { title: title.trim(), description: textOf(html) ? html : "", category: worksite || null, duration_kind: duration, ...(d.hubs.length > 1 ? { hub_id: hub } : {}) },
      {
        onSuccess: (r) => void navigate(r.lien.replace(/^\/app/, ""), { state: { message: r.notice } }),
        onError: (err) => {
          const refusal = err instanceof ApiError ? (err.details as { error?: { field?: string; message?: string } }).error : undefined;
          const field = refusal?.field as Field | undefined;
          if (field && ["title", "category", "duration_kind", "description"].includes(field)) return refuse(field, refusal?.message ?? "Ce champ est refusé.");
          setAlert(refusal?.message ?? "Ton idée n'a pas pu être envoyée. Ton texte est gardé : réessaie.");
        },
      },
    );
  };

  const fieldError = (c: Field) =>
    errorOf(c) && (
      <p key={error?.n} id={`${ids}-${c}-erreur`} role="alert" className={fieldErrorClass}>
        {errorOf(c)}
      </p>
    );

  return (
    <form noValidate onSubmit={send} className={`${memberCard} flex flex-col gap-6`} data-testid="proposal-form">
      {alert && (
        <p key={nAlert} ref={alertRef} tabIndex={-1} role="alert" className={memberAlert}>
          {alert}
        </p>
      )}
      {d.hubs.length > 1 && (
        <SearchableList
          label="Hub"
          visibleLabel={labelClass}
          options={d.hubs.map((h) => ({ valeur: String(h.id), libelle: h.nom }))}
          valeur={String(hub)}
          onChoose={(v) => setHub(Number(v))}
          testId="proposal-hub"
        />
      )}
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-titre`} className={labelClass}>
          Titre
        </label>
        <input
          ref={titleField}
          id={`${ids}-titre`}
          type="text"
          maxLength={120}
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          placeholder="Ex. Animer un atelier de greffe au printemps"
          aria-invalid={errorOf("title") ? true : undefined}
          aria-describedby={described("title")}
          className={fieldClass}
          data-testid="proposal-title"
        />
        {fieldError("title")}
      </div>
      <div className="flex flex-col gap-1">
        <Body ids={ids} editor={editor} initial="" libelle="Ton idée" erreur={errorOf("description")} cle={error?.n ?? 0} />
        <p className="m-0 text-xs text-texte-discret">Ce qu'il y aurait à faire, pourquoi c'est utile, avec qui.</p>
      </div>
      <div className="grid gap-4 sm:grid-cols-2">
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-chantier`} className={labelClass}>
            Chantier
          </label>
          <select
            ref={worksiteField}
            id={`${ids}-chantier`}
            value={worksite}
            onChange={(e) => setWorksite(e.target.value)}
            aria-invalid={errorOf("category") ? true : undefined}
            aria-describedby={described("category")}
            className={fieldClass}
          >
            <option value="">Choisir un chantier</option>
            {d.chantiers.map((c) => (
              <option key={c.cle} value={c.cle}>
                {c.libelle}
              </option>
            ))}
          </select>
          {fieldError("category")}
        </div>
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-duree`} className={labelClass}>
            Durée
          </label>
          <select
            ref={durationField}
            id={`${ids}-duree`}
            value={duration}
            onChange={(e) => setDuration(e.target.value)}
            aria-invalid={errorOf("duration_kind") ? true : undefined}
            aria-describedby={described("duration_kind")}
            className={fieldClass}
          >
            {d.durations.map((c) => (
              <option key={c.cle} value={c.cle}>
                {c.libelle}
              </option>
            ))}
          </select>
          {fieldError("duration_kind")}
        </div>
      </div>
      <div className="flex flex-wrap items-center justify-end gap-3">
        <Link to="/member/missions" className="inline-flex min-h-11 items-center px-2 text-sm text-texte-discret underline focus-visible:outline-2 focus-visible:outline-prune">
          Annuler
        </Link>
        <button type="submit" aria-disabled={propose.isPending || undefined} className={fullButton} data-testid="proposal-submit">
          {propose.isPending ? "Envoi…" : "Proposer"}
        </button>
      </div>
    </form>
  );
}
