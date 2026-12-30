import { useEffect, useId, useRef, useState } from "react";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useSavePositioning, usePositioning, type Choice, type Positioning as Data } from "../../api/memberMissions";
import { useAlertText } from "../../lib/announce";
import { initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { field as fieldClass, label as labelClass } from "../project/editing";
import { memberAlert as memberAlertClass, fullButton as fullButtonClass, memberCard as memberCardClass, Refusal, h1Title as h1TitleClass } from "./ProposeMission";

// « Mon positionnement », d'après l'écran My Semisto
// (app/views/my_semisto/hero_profile/show.html.erb) : le questionnaire du
// Welcome Day, relu tel quel, et les alertes des missions de ses chantiers.
// Ses phrases viennent de l'API (les clés i18n de la v1).

const cardChoiceClass =
  "flex min-h-11 cursor-pointer items-start gap-2 rounded-xl border border-encre/14 px-3 py-2 text-sm text-encre hover:border-prune has-[:checked]:border-prune has-[:checked]:bg-tuile-lavande has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune";
const captionClass = "p-0 text-sm font-bold text-encre";
const fieldErrorClass = "m-0 text-sm font-bold text-alerte";

export function Positioning() {
  const query = usePositioning();
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const failure = initialFailure(query);
  useFocusToArrival(d ? "positionnement" : failure ? "echec" : null, h1);

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-4 pb-10" data-testid="positioning">
      <Breadcrumb items={[{ libelle: "Accueil", to: "/" }, { libelle: "Missions", to: "/member/missions" }, { libelle: "Mon positionnement" }]} />
      <header className="flex flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className={h1TitleClass}>
          Mon positionnement
        </h1>
        {d && <p className="m-0 text-encre-douce">{d.textes.intro}</p>}
      </header>
      {d ? (
        <Questionnaire d={d} />
      ) : failure ? (
        <Refusal query={query} quoi="ton positionnement" testId="positioning" />
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

function Questionnaire({ d }: { d: Data }) {
  const ids = useId();
  const navigate = useNavigate();
  const save = useSavePositioning();
  const t = d.textes;
  const [path, setPath] = useState(d.path);
  const [worksites, setWorksites] = useState(d.chantiers);
  const [time, setTime] = useState(d.time);
  const [duration, setDuration] = useState(d.duration);
  const [texts, setTexts] = useState({ location: d.location, profession: d.profession, attracted: d.attracted, contributions: d.contributions, message: d.message });
  const [alerts, setAlerts] = useState(d.hero_alerts);
  const [worksiteError, setWorksiteError] = useState<{ texte: string; n: number } | null>(null);
  const [alert, setAlert, nAlert] = useAlertText();
  const alertRef = useRef<HTMLParagraphElement>(null);
  const firstWorksite = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (worksiteError) firstWorksite.current?.focus();
  }, [worksiteError]);
  useEffect(() => {
    if (alert) alertRef.current?.focus();
  }, [alert, nAlert]);

  const refuseWorksites = (text: string) => setWorksiteError((e) => ({ texte: text, n: (e?.n ?? 0) + 1 }));

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    if (d.lecture_seule || save.isPending) return;
    setAlert(null);
    if (worksites.length > d.max_chantiers) return refuseWorksites(`Choisis ${d.max_chantiers} chantiers au plus.`);
    setWorksiteError(null);
    save.mutate(
      { path, chantiers: worksites, time, duration, ...texts, hero_alerts: alerts },
      {
        onSuccess: (r) => void navigate(r.lien.replace(/^\/app/, ""), { state: { message: r.notice } }),
        onError: (err) => {
          const refusal = err instanceof ApiError ? (err.details as { error?: { field?: string; message?: string } }).error : undefined;
          if (refusal?.field === "chantiers") return refuseWorksites(refusal.message ?? `Choisis ${d.max_chantiers} chantiers au plus.`);
          setAlert(refusal?.message ?? "Ton positionnement n'a pas pu être enregistré. Tes réponses sont gardées : réessaie.");
        },
      },
    );
  };

  const radios = (name: string, choice: Choice[], value: string | null, change: (v: string) => void) =>
    choice.map((c) => (
      <label key={c.cle} className={cardChoiceClass}>
        <input type="radio" name={`${ids}-${name}`} value={c.cle} checked={value === c.cle} onChange={() => change(c.cle)} className="mt-1 size-4 flex-none accent-prune" data-testid={`positioning-${name}-${c.cle}`} />
        <span>{c.libelle}</span>
      </label>
    ));

  const text = (key: keyof typeof texts, label: string, opts: { long?: boolean; max: number; placeholder?: string }) => (
    <div className="flex flex-col gap-1">
      <label htmlFor={`${ids}-${key}`} className={labelClass}>
        {label}
      </label>
      {opts.long ? (
        <textarea
          id={`${ids}-${key}`}
          rows={3}
          maxLength={opts.max}
          value={texts[key]}
          placeholder={opts.placeholder}
          onChange={(e) => setTexts((x) => ({ ...x, [key]: e.target.value }))}
          className={fieldClass}
          data-testid={`positioning-${key}`}
        />
      ) : (
        <input
          id={`${ids}-${key}`}
          type="text"
          maxLength={opts.max}
          value={texts[key]}
          placeholder={opts.placeholder}
          onChange={(e) => setTexts((x) => ({ ...x, [key]: e.target.value }))}
          className={fieldClass}
          data-testid={`positioning-${key}`}
        />
      )}
    </div>
  );

  return (
    <form noValidate onSubmit={send} className={`${memberCardClass} flex flex-col gap-7`} data-testid="positioning-form">
      {d.lecture_seule && (
        <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre" data-testid="positioning-prise">
          Tu regardes My Semisto à la place d'un membre : son positionnement se lit, il ne s'écrit qu'en son nom propre.
        </p>
      )}
      {alert && (
        <p key={nAlert} ref={alertRef} tabIndex={-1} role="alert" className={memberAlertClass}>
          {alert}
        </p>
      )}
      <fieldset disabled={d.lecture_seule} className="m-0 flex min-w-0 flex-col gap-7 border-0 p-0">
        <fieldset className="m-0 min-w-0 border-0 p-0">
          <legend className={captionClass}>{t.path_label}</legend>
          <div className="mt-2 grid gap-2 sm:grid-cols-2">{radios("path", d.choix.paths, path, setPath)}</div>
        </fieldset>

        <fieldset className="m-0 min-w-0 border-0 p-0" aria-describedby={worksiteError ? `${ids}-chantiers-aide ${ids}-chantiers-erreur` : `${ids}-chantiers-aide`}>
          <legend className={captionClass}>{t.chantiers_label}</legend>
          <p id={`${ids}-chantiers-aide`} className="m-0 text-xs text-texte-discret">
            {t.chantiers_hint}
          </p>
          <div className="mt-2 grid gap-2 sm:grid-cols-2">
            {d.choix.chantiers.map((c, i) => (
              <label key={c.cle} className={cardChoiceClass}>
                <input
                  ref={i === 0 ? firstWorksite : undefined}
                  type="checkbox"
                  value={c.cle}
                  checked={worksites.includes(c.cle)}
                  onChange={(e) => setWorksites((x) => (e.target.checked ? [...x, c.cle] : x.filter((k) => k !== c.cle)))}
                  aria-invalid={worksiteError ? true : undefined}
                  className="mt-1 size-4 flex-none accent-prune"
                  data-testid={`positioning-chantier-${c.cle}`}
                />
                <span>{c.libelle}</span>
              </label>
            ))}
          </div>
          {worksiteError && (
            <p key={worksiteError.n} id={`${ids}-chantiers-erreur`} role="alert" className={`${fieldErrorClass} mt-2`}>
              {worksiteError.texte}
            </p>
          )}
        </fieldset>

        <div className="grid gap-7 sm:grid-cols-2">
          <fieldset className="m-0 min-w-0 border-0 p-0">
            <legend className={captionClass}>{t.time_label}</legend>
            <div className="mt-2 flex flex-col gap-2">{radios("time", d.choix.times, time, setTime)}</div>
          </fieldset>
          <fieldset className="m-0 min-w-0 border-0 p-0">
            <legend className={captionClass}>{t.duration_label}</legend>
            <div className="mt-2 flex flex-col gap-2">{radios("duration", d.choix.durations, duration, setDuration)}</div>
          </fieldset>
        </div>

        <div className="grid gap-4 sm:grid-cols-2">
          {text("location", t.location, { max: 120, placeholder: t.location_placeholder })}
          {text("profession", t.profession, { max: 200 })}
        </div>
        {text("attracted", t.attracted, { long: true, max: d.text_limit })}
        {text("contributions", t.contributions, { long: true, max: d.text_limit, placeholder: t.contributions_placeholder })}
        {text("message", t.message, { long: true, max: d.text_limit })}

        <div className="flex flex-wrap items-center gap-3 border-t border-encre/10 pt-5">
          <label className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-sm text-encre">
            <input type="checkbox" checked={alerts} onChange={(e) => setAlerts(e.target.checked)} className="size-4 flex-none accent-prune" data-testid="positioning-alerts" />
            {t.alerts}
          </label>
          {!d.lecture_seule && (
            <button type="submit" aria-disabled={save.isPending || undefined} className={`${fullButtonClass} ml-auto`} data-testid="positioning-submit">
              {save.isPending ? "Enregistrement…" : t.submit}
            </button>
          )}
        </div>
      </fieldset>
    </form>
  );
}
