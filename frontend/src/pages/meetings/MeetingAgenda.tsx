import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { ApiError } from "../../api/client";
import {
  useAddPoint,
  useCoverPoint,
  useEditPoint,
  useFinishPoint,
  useMoveToPoint,
  useRemovePoint,
  useReorderPoints,
  type AgendaPoint,
  type MeetingPage,
  type PointFields,
} from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { useRefocus, type Feedback } from "./Common";
import { PointClock } from "./MeetingClock";
import { PointNote } from "./PointNote";

// The agenda of a meeting, read by everyone and held by its organizers, after
// the v1 agenda section: add a point or a break at the end, edit it, move it up
// or down, remove it, mark a point covered or back to be covered. Every gesture
// goes through the existing agenda_items doors; the model's organizer guard
// stays the judge (403 organizers_only).

const POINT_STATE: Record<AgendaPoint["state"], string | null> = {
  current: "en cours",
  covered: "traité",
  pause: null,
  pending: "à traiter",
};

const petit = `inline-flex min-h-11 min-w-11 items-center justify-center rounded-full border border-encre/14 bg-white px-3 text-sm font-bold text-encre aria-disabled:cursor-not-allowed aria-disabled:opacity-50 ${focus}`;
const petitDanger = petit.replace("border border-encre/14", "border-2 border-alerte").replace("text-encre", "text-alerte");
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`;
const etiquette = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce";

export function MeetingAgenda({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const titre = useRef<HTMLHeadingElement>(null);
  const refocus = useRefocus();
  const organise = m.can_organize;
  const points = m.agenda;
  const n = points.filter((p) => p.kind === "point").length;
  const covered = points.filter((p) => p.state === "covered").length;
  const [edition, setEdition] = useState<number | null>(null);
  const [suppression, setSuppression] = useState<number | null>(null);
  const [ajout, setAjout] = useState(false);
  const [note, setNote] = useState<number | null>(null);
  const enCours = organise && m.status === "running" && !m.cancelled;

  const reorder = useReorderPoints(m.id);
  const cover = useCoverPoint(m.id);
  const remove = useRemovePoint(m.id);
  const passer = useMoveToPoint(m.id);
  const terminer = useFinishPoint(m.id);
  const occupe = reorder.isPending || cover.isPending || remove.isPending || passer.isPending || terminer.isPending;

  const allerAuPoint = (p: AgendaPoint) => {
    if (occupe) return;
    passer.mutate(p.id, {
      onSuccess: () => {
        feedback.announce(`On passe à « ${p.title} ».`);
        refocus(`${p.id}-finish`);
      },
      onError: feedback.fail,
    });
  };

  const finirLePoint = (p: AgendaPoint) => {
    if (occupe) return;
    terminer.mutate(undefined, {
      onSuccess: () => {
        feedback.announce(`« ${p.title} » est terminé.`);
        titre.current?.focus();
      },
      onError: feedback.fail,
    });
  };

  const deplacer = (p: AgendaPoint, sens: -1 | 1) => {
    const i = points.findIndex((x) => x.id === p.id);
    const j = i + sens;
    if (occupe || j < 0 || j >= points.length) return;
    const ids = points.map((x) => x.id);
    [ids[i], ids[j]] = [ids[j]!, ids[i]!];
    reorder.mutate(ids, {
      onSuccess: () => {
        feedback.announce(`« ${p.title} » ${sens < 0 ? "monte" : "descend"} en position ${j + 1} sur ${points.length}.`);
        // Arrived at an end, its button is off: the focus goes to the other one.
        const bout = sens < 0 ? j === 0 : j === points.length - 1;
        refocus(`${p.id}-${bout ? (sens < 0 ? "down" : "up") : sens < 0 ? "up" : "down"}`);
      },
      onError: feedback.fail,
    });
  };

  const basculer = (p: AgendaPoint) => {
    if (occupe) return;
    const traite = p.state !== "covered";
    cover.mutate(
      { pointId: p.id, covered: traite },
      {
        onSuccess: () => {
          feedback.announce(traite ? `« ${p.title} » est traité.` : `« ${p.title} » est de nouveau à traiter.`);
          refocus(`${p.id}-cover`);
        },
        onError: feedback.fail,
      },
    );
  };

  const supprimer = (p: AgendaPoint) => {
    if (occupe) return;
    remove.mutate(p.id, {
      onSuccess: () => {
        setSuppression(null);
        feedback.announce(`« ${p.title} » est retiré de l'ordre du jour.`);
        titre.current?.focus();
      },
      onError: feedback.fail,
    });
  };

  return (
    <section aria-labelledby="meeting-agenda" className="flex flex-col gap-3">
      <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-2">
        <div className="flex flex-wrap items-baseline gap-x-3">
          <h2 id="meeting-agenda" ref={titre} tabIndex={-1} className="m-0 text-xl font-extrabold text-encre outline-none">
            Ordre du jour
          </h2>
          {n > 0 && <span className="text-sm text-texte-discret">{`${covered}/${n} ${n > 1 ? "points traités" : "point traité"}`}</span>}
        </div>
        {organise && !ajout && (
          <button type="button" onClick={() => setAjout(true)} className={`${bouton} bg-encre text-white`} data-focus="add-point">
            Ajouter un point ou une pause
          </button>
        )}
      </div>

      {points.length === 0 ? (
        <p className="m-0 italic text-texte-discret">Pas encore d'ordre du jour.</p>
      ) : (
        <ol className="m-0 flex list-none flex-col gap-3 p-0" data-testid="meeting-agenda">
          {points.map((p, i) => {
            const state = POINT_STATE[p.state];
            // The current point of a running meeting lives: « 35 min / 25 min » (spent / planned).
            const horloge = p.state === "current" && p.current_since && m.status === "running";
            const meta = [horloge || !p.duration_minutes ? null : `${p.duration_minutes} min`, p.owner].filter(Boolean).join(" · ");
            if (edition === p.id)
              return (
                <li key={p.id} className={`${carte} p-4`}>
                  <PointForm
                    m={m}
                    point={p}
                    feedback={feedback}
                    onDone={(t) => {
                      setEdition(null);
                      if (t) feedback.announce(`« ${t} » est enregistré.`);
                      refocus(`${p.id}-edit`);
                    }}
                  />
                </li>
              );
            return (
              <li key={p.id} className={`min-w-0 ${p.kind === "pause" ? "rounded-xl border border-dashed border-encre/20 px-4 py-2 text-encre-douce" : `${carte} p-4`}`}>
                <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
                  <h3 className={`m-0 min-w-0 break-words text-base ${p.kind === "pause" ? "font-bold" : "font-extrabold"} ${p.state === "covered" ? "text-texte-discret" : "text-encre"}`}>{p.title}</h3>
                  <span className="flex flex-wrap items-center gap-2 text-sm text-texte-discret">
                    {meta}
                    {horloge && <PointClock since={p.current_since!} planned={p.duration_minutes} />}
                    {state && (
                      <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${p.state === "current" ? "bg-tuile-pousse text-ton-succes" : p.state === "covered" ? "bg-encre/7 text-encre-douce" : "bg-tuile-ble text-ton-attention"}`}>
                        {state}
                      </span>
                    )}
                  </span>
                </div>
                {p.description_html && <RichText html={p.description_html} level={4} className="mt-1 text-encre-douce" />}
                {p.note_html && note !== p.id && (
                  <div className="mt-3 border-l-4 border-prune/20 pl-3">
                    <p className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">Note du point</p>
                    <RichText html={p.note_html} level={4} />
                  </div>
                )}
                {note === p.id && (
                  <PointNote
                    m={m}
                    point={p}
                    feedback={feedback}
                    onClose={() => {
                      setNote(null);
                      refocus(`${p.id}-note`);
                    }}
                  />
                )}
                {(p.can_note && note !== p.id) || enCours ? (
                  <div className="mt-3 flex flex-wrap items-center gap-2" role="group" aria-label={`Note et avancement de « ${p.title} »`}>
                    {enCours && p.state === "current" && (
                      <button type="button" data-focus={`${p.id}-finish`} aria-disabled={occupe || undefined} onClick={() => finirLePoint(p)} className={`${petit} border-2 border-prune text-prune`}>
                        Terminer ce point{" "}<span className="sr-only">« {p.title} »</span>
                      </button>
                    )}
                    {enCours && p.state !== "current" && (
                      <button type="button" data-focus={`${p.id}-current`} aria-disabled={occupe || undefined} onClick={() => allerAuPoint(p)} className={`${petit} border-2 border-prune text-prune`}>
                        Passer à ce point{" "}<span className="sr-only">« {p.title} »</span>
                      </button>
                    )}
                    {p.can_note && note !== p.id && (
                      <button
                        type="button"
                        data-focus={`${p.id}-note`}
                        onClick={() => {
                          setNote(p.id);
                        }}
                        className={petit}
                      >
                        {p.note_html ? "Modifier la note du point" : "Écrire la note du point"}{" "}<span className="sr-only">« {p.title} »</span>
                      </button>
                    )}
                  </div>
                ) : null}
                {organise && (
                  <div className="mt-3 flex flex-wrap items-center gap-2" role="group" aria-label={`Gestes sur « ${p.title} »`}>
                    {p.kind === "point" && (
                      <button type="button" data-focus={`${p.id}-cover`} aria-disabled={occupe || undefined} onClick={() => basculer(p)} className={petit}>
                        {p.state === "covered" ? "Marquer à traiter" : "Marquer traité"}
                        {" "}<span className="sr-only">« {p.title} »</span>
                      </button>
                    )}
                    <button type="button" data-focus={`${p.id}-up`} aria-disabled={occupe || i === 0 || undefined} onClick={() => deplacer(p, -1)} className={petit}>
                      Monter{" "}<span className="sr-only">« {p.title} »</span>
                    </button>
                    <button type="button" data-focus={`${p.id}-down`} aria-disabled={occupe || i === points.length - 1 || undefined} onClick={() => deplacer(p, 1)} className={petit}>
                      Descendre{" "}<span className="sr-only">« {p.title} »</span>
                    </button>
                    <button type="button" data-focus={`${p.id}-edit`} onClick={() => setEdition(p.id)} className={petit}>
                      Modifier{" "}<span className="sr-only">« {p.title} »</span>
                    </button>
                    {suppression === p.id ? (
                      <span
                        role="group"
                        aria-labelledby={`point-${p.id}-remove-q`}
                        className="flex flex-wrap items-center gap-2"
                        data-testid="point-remove-confirm"
                        onKeyDown={(e) => {
                          if (e.key === "Escape") {
                            e.preventDefault();
                            setSuppression(null);
                            refocus(`${p.id}-remove`);
                          }
                        }}
                      >
                        <span id={`point-${p.id}-remove-q`} className="text-sm font-bold text-encre">
                          Supprimer cette ligne de l'ordre du jour ?
                        </span>
                        <button type="button" data-focus={`${p.id}-remove-yes`} aria-disabled={occupe || undefined} onClick={() => supprimer(p)} className={petitDanger}>
                          Oui, supprimer{" "}<span className="sr-only">« {p.title} »</span>
                        </button>
                        <button
                          type="button"
                          onClick={() => {
                            setSuppression(null);
                            refocus(`${p.id}-remove`);
                          }}
                          className={petit}
                        >
                          Non
                        </button>
                      </span>
                    ) : (
                      <button
                        type="button"
                        data-focus={`${p.id}-remove`}
                        onClick={() => {
                          setSuppression(p.id);
                          refocus(`${p.id}-remove-yes`);
                        }}
                        className={petit}
                      >
                        Supprimer{" "}<span className="sr-only">« {p.title} »</span>
                      </button>
                    )}
                  </div>
                )}
              </li>
            );
          })}
        </ol>
      )}

      {organise && ajout && (
        <div className={`${carte} p-4`}>
          <PointForm
            m={m}
            feedback={feedback}
            onDone={(t) => {
              if (t) {
                feedback.announce(`« ${t} » ajouté en fin d'ordre du jour.`);
                return;
              }
              setAjout(false);
              refocus("add-point");
            }}
          />
        </div>
      )}
    </section>
  );
}

type Errors = Partial<Record<"title" | "duration", string>>;

// Adding (no `point`) keeps the form open for the next line and gives the focus
// back to the title; editing closes it. `onDone(title)` on success, `onDone(null)`
// on cancel.
function PointForm({ m, point, feedback, onDone }: { m: MeetingPage; point?: AgendaPoint; feedback: Feedback; onDone: (title: string | null) => void }) {
  const ajouter = useAddPoint(m.id);
  const modifier = useEditPoint(m.id);
  const enCours = ajouter.isPending || modifier.isPending;
  const [kind, setKind] = useState<PointFields["kind"]>(point?.kind ?? "point");
  const [title, setTitle] = useState(point?.kind === "pause" && point.title === "Pause" ? "" : (point?.title ?? ""));
  const [owner, setOwner] = useState(point?.owner_id ? String(point.owner_id) : "");
  const [duration, setDuration] = useState(point?.duration_minutes ? String(point.duration_minutes) : "");
  const [errors, setErrors] = useState<{ e: Errors; n: number }>({ e: {}, n: 0 });
  const champTitre = useRef<HTMLInputElement>(null);
  const champDuree = useRef<HTMLInputElement>(null);
  const ident = point ? `point-${point.id}` : "point-nouveau";

  useEffect(() => champTitre.current?.focus(), []);
  useEffect(() => {
    if (errors.e.title) champTitre.current?.focus();
    else if (errors.e.duration) champDuree.current?.focus();
  }, [errors]);

  const envoyer = (ev: FormEvent) => {
    ev.preventDefault();
    if (enCours) return;
    const e: Errors = {};
    const t = title.trim();
    if (kind === "point" && !t) e.title = "Donne un titre au point.";
    const d = duration.trim();
    if (d && !/^\d+$/.test(d)) e.duration = "La durée se compte en minutes entières.";
    else if (d && Number(d) <= 0) e.duration = "La durée se compte en minutes entières.";
    if (Object.keys(e).length) {
      setErrors((x) => ({ e, n: x.n + 1 }));
      return;
    }
    setErrors((x) => ({ e: {}, n: x.n }));
    const champs: PointFields = { kind, title: t, owner_id: kind === "point" && owner ? Number(owner) : null, duration_minutes: d ? Number(d) : null };
    const fini = () => {
      const libelle = t || "Pause";
      if (!point) {
        setTitle("");
        setDuration("");
        setOwner("");
        champTitre.current?.focus();
      }
      onDone(libelle);
    };
    const echec = (x: unknown) => {
      if (x instanceof ApiError && x.code === "invalid") setErrors((y) => ({ e: { title: "Ce point n'a pas pu être enregistré : vérifie le titre, la durée et le porteur." }, n: y.n + 1 }));
      else feedback.fail(x);
    };
    if (point) modifier.mutate({ pointId: point.id, ...champs }, { onSuccess: fini, onError: echec });
    else ajouter.mutate(champs, { onSuccess: fini, onError: echec });
  };

  const err = (k: keyof Errors): Record<string, unknown> =>
    errors.e[k] ? { "aria-invalid": true, "aria-describedby": `${ident}-${k}-erreur` } : {};
  const message = (k: keyof Errors): ReactNode =>
    errors.e[k] ? (
      <span key={errors.n} id={`${ident}-${k}-erreur`} role="alert" className="text-sm font-bold text-alerte">
        {errors.e[k]}
      </span>
    ) : null;

  return (
    <form
      noValidate
      onSubmit={envoyer}
      onKeyDown={(e) => {
        // Escape in an open list closes the list, not the form.
        if (e.key === "Escape" && (e.target as HTMLElement).getAttribute("aria-expanded") !== "true") {
          e.preventDefault();
          onDone(null);
        }
      }}
      aria-label={point ? `Modifier « ${point.title} »` : "Ajouter un point ou une pause"}
      className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4"
      data-testid={point ? "point-edit-form" : "point-add-form"}
    >
      <fieldset className="m-0 flex min-w-0 flex-wrap items-center gap-x-4 border-0 p-0 sm:col-span-2 lg:col-span-4">
        <legend className="mb-1 p-0 text-sm font-bold text-encre-douce">Nature</legend>
        {(["point", "pause"] as const).map((k) => (
          <label key={k} className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
            <input type="radio" name={`${ident}-kind`} value={k} checked={kind === k} onChange={() => setKind(k)} className={`h-5 w-5 accent-prune ${focus}`} />
            {k === "point" ? "Point" : "Pause"}
          </label>
        ))}
      </fieldset>
      <div className={`${etiquette} sm:col-span-2`}>
        <label htmlFor={`${ident}-title`}>{kind === "point" ? "Titre du point" : "Titre de la pause (optionnel)"}</label>
        <input id={`${ident}-title`} ref={champTitre} value={title} onChange={(e) => setTitle(e.target.value)} maxLength={500} autoComplete="off" className={champ} {...err("title")} />
        {message("title")}
      </div>
      {kind === "point" && (
        <div className={etiquette}>
          <span aria-hidden="true">Porteur (optionnel)</span>
          <ListeCherchable
            etiquette="Porteur (optionnel)"
            options={[{ valeur: "", libelle: "Personne" }, ...m.owner_options.map((o) => ({ valeur: String(o.id), libelle: o.name }))]}
            valeur={owner}
            onChoisir={setOwner}
            testId="point-owner"
          />
        </div>
      )}
      <div className={etiquette}>
        <label htmlFor={`${ident}-duration`}>Durée en minutes (optionnel)</label>
        <input id={`${ident}-duration`} ref={champDuree} inputMode="numeric" value={duration} onChange={(e) => setDuration(e.target.value)} autoComplete="off" className={champ} {...err("duration")} />
        {message("duration")}
      </div>
      <div className="flex flex-wrap items-center gap-2 sm:col-span-2 lg:col-span-4">
        <button type="submit" aria-disabled={enCours || undefined} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {enCours ? "Enregistrement…" : point ? "Enregistrer" : "Ajouter"}
        </button>
        <button type="button" onClick={() => onDone(null)} className={`${bouton} border border-encre/14 bg-white text-encre-douce`}>
          {point ? "Annuler" : "Fermer"}
        </button>
      </div>
    </form>
  );
}
