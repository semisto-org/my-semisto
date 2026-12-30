import { useId, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useSaveAttendances, useExperienceAttendances, type ExperienceAttendanceData } from "../../api/memberExperience";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Failure, initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { NotFound } from "../NotFound";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import "../../styles/herbarium.css";

// Les présences d'une session, d'après l'écran My Semisto
// (my_semisto/experience/attendance) : une colonne par séance, une ligne par
// inscrit (son nom seulement). Une séance se coche à partir de son jour.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white";
const serif = "font-[family-name:var(--font-display)] font-medium text-encre";
const buttonClass = `inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-semibold text-white hover:bg-encre-douce ${focus}`;

export function ExperienceAttendancePage() {
  const { id } = useParams();
  const query = useExperienceAttendances(id);
  const title = useRef<HTMLHeadingElement>(null);
  const p = query.data;
  const refusal = query.error instanceof ApiError ? query.error : null;
  useFocusToArrival(p ? `presences-${id}` : refusal?.status === 403 ? "reserve" : query.isError ? "erreur" : null, title);

  if (refusal?.status === 404 && refusal.code !== "no_member" && !p) return <NotFound />;

  const sessionTo = p ? p.back.href.replace(/^\/app/, "") : `/member/experience/${id ?? ""}`;
  const back = (
    <Breadcrumb
      items={[
        { libelle: "Accueil", to: "/" },
        { libelle: "Semisto Experience", to: "/member/experience" },
        { libelle: p?.back.label ?? "Session", to: sessionTo },
        { libelle: "Présences" },
      ]}
    />
  );

  if (!p)
    return (
      <div className="hb-page mx-auto flex max-w-4xl flex-col gap-4 pb-10">
        {back}
        <h1 ref={title} tabIndex={-1} className={`m-0 text-3xl focus:outline-none ${serif}`}>
          Présences
        </h1>
        {refusal?.status === 404 ? (
          <p className={`m-0 p-5 text-encre-douce ${cardClass}`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
        ) : refusal?.status === 403 ? (
          <p className={`m-0 p-5 text-encre-douce ${cardClass}`} data-testid="experience-reserve">
            Semisto Experience est réservé aux membres de l'association.
          </p>
        ) : initialFailure(query) ? (
          <Failure quoi="les présences" query={query} testId="experience-presences-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement des présences…
          </p>
        )}
      </div>
    );

  return (
    <div className="hb-page mx-auto flex max-w-4xl flex-col gap-5 pb-10" data-testid="experience-presences">
      {back}
      <header>
        <h1 ref={title} tabIndex={-1} className={`m-0 text-3xl focus:outline-none ${serif}`}>
          {p.title}
        </h1>
        <p className="m-0 mt-1 text-sm text-texte-discret [overflow-wrap:anywhere]">{p.subtitle}</p>
      </header>
      <section className={`${cardClass} p-6`} aria-label={p.title}>
        {p.empty ? <p className="m-0 text-sm text-texte-discret">{p.empty}</p> : <Grid p={p} />}
      </section>
    </div>
  );
}

const checkbox_ = (entry: number, registered: number) => `${entry}-${registered}`;
const checked = (p: ExperienceAttendanceData) => new Set(p.participants.flatMap((i) => i.present.map((e) => checkbox_(e, i.id))));

function Grid({ p }: { p: ExperienceAttendanceData }) {
  const { id } = useParams();
  const uid = useId();
  const saveButton = useRef<HTMLButtonElement>(null);
  const [checkboxes, setCheckboxes] = useState(() => checked(p));
  const [error, setError, nError] = useAlertText();
  const [announcement, announce] = useAnnouncer();
  const save = useSaveAttendances(id);
  const open = p.entries.some((e) => e.open);

  const toggle = (key: string) =>
    setCheckboxes((before) => {
      const after = new Set(before);
      if (after.has(key)) after.delete(key);
      else after.add(key);
      return after;
    });

  const send = async (ev: FormEvent) => {
    ev.preventDefault();
    if (save.isPending) return;
    setError(null);
    try {
      const r = await save.mutateAsync([...checkboxes]);
      // Les cases reprennent ce que le serveur a gardé (une séance à venir ne bouge pas).
      setCheckboxes(checked(r.experience_attendance));
      announce(r.notice);
    } catch (err) {
      // Un refus nommé (la prise d'identité, par exemple) se dit avec la phrase du serveur.
      const e = err instanceof ApiError ? (err.details.error as { message?: unknown } | undefined) : undefined;
      setError(typeof e?.message === "string" ? e.message : "Les présences ne sont pas enregistrées : réessaie dans un instant.");
      saveButton.current?.focus();
    }
  };

  return (
    <form onSubmit={send} noValidate>
      {p.not_yet && (
        <p className="m-0 mb-4 text-sm text-texte-discret" data-testid="presences-pas-encore">
          {p.not_yet}
        </p>
      )}
      <div tabIndex={0} role="region" aria-label="Tableau des présences, défilable" className={`overflow-x-auto rounded-lg ${focus}`}>
        <table className="w-full text-sm">
          <caption className="sr-only">{p.title}</caption>
          <thead>
            <tr className="text-left text-xs uppercase tracking-[0.1em] text-texte-discret">
              <th scope="col" className="py-2 pr-4 font-semibold">
                {p.people_label}
              </th>
              {p.entries.map((e) => (
                <th key={e.id} scope="col" className="whitespace-nowrap px-2 py-2 text-center font-semibold">
                  {e.long_label ? (
                    <abbr title={e.long_label} className="no-underline">
                      {e.label}
                    </abbr>
                  ) : (
                    e.label
                  )}
                </th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-encre/7">
            {p.participants.map((i) => (
              <tr key={i.id} data-testid="presences-ligne">
                <th scope="row" className="py-1 pr-4 text-left font-normal text-encre [overflow-wrap:anywhere]">
                  {i.name}
                </th>
                {p.entries.map((e) => {
                  const key = checkbox_(e.id, i.id);
                  return (
                    <td key={e.id} className="px-2 py-1 text-center">
                      <label className="inline-flex min-h-11 min-w-11 cursor-pointer items-center justify-center">
                        <input
                          type="checkbox"
                          checked={checkboxes.has(key)}
                          disabled={!e.open}
                          onChange={() => toggle(key)}
                          aria-label={`${i.name}, ${e.long_label ?? e.label}`}
                          className={`h-5 w-5 accent-[#2D6A4F] disabled:cursor-not-allowed ${focus}`}
                        />
                      </label>
                    </td>
                  );
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {open && (
        <>
          {p.count && <p className="m-0 mt-4 text-sm text-texte-discret">{p.count}</p>}
          {error && (
            <p key={nError} id={`${uid}-erreur`} role="alert" className="m-0 mt-3 text-sm font-semibold text-alerte">
              {error}
            </p>
          )}
          <button
            ref={saveButton}
            type="submit"
            aria-disabled={save.isPending || undefined}
            aria-describedby={error ? `${uid}-erreur` : undefined}
            className={`mt-4 ${buttonClass}`}
          >
            {p.save_label}
          </button>
        </>
      )}
      <p role="status" className="sr-only" data-testid="experience-presences-annonce">
        {announcement}
      </p>
    </form>
  );
}
