import { useId, useMemo, useRef, useState, type FormEvent } from "react";
import { Link, useSearchParams } from "react-router";
import { useDecisions, useDismissDecision, useRestoreDecision, useSaveDecision, type Decision, type DecisionRegister } from "../api/decisions";
import { Avatar } from "../ui/Avatar";
import { Button, classesBouton, FOCUS } from "../ui/Button";
import { Chip } from "../ui/Chip";
import { SearchInput, SegmentedControl, TextField } from "../ui/Champs";
import { PageHeader } from "../ui/PageHeader";
import { PoleChip, poleFromKey } from "../ui/PoleChip";
import { EmptyState, ToastProvider, useToast } from "../ui/Retours";
import { SearchSelect } from "../ui/SearchSelect";
import { Tiroir } from "../ui/Tiroir";
import { LoadState, refusal } from "./meetings/Common";

// The collective's register of decisions (Michael, 2026-12-24): what was decided
// in every meeting, in one place, searchable, with who carries it, for which
// pole, and the decision that replaced it. Meeting by meeting, newest first.

type Status = "current" | "replaced" | "all";
const STATUSES: { valeur: Status; libelle: string }[] = [
  { valeur: "current", libelle: "En vigueur" },
  { valeur: "replaced", libelle: "Remplacées" },
  { valeur: "all", libelle: "Toutes" },
];
// Meetings shown at first; the rest on demand.
const BATCH = 25;

const longDate = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" });
const day = (iso: string) => longDate.format(new Date(iso));
const plain = (text: string) =>
  text
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase();
const haystack = (d: Decision) => plain([d.subject, d.outcome, d.minutes_line, d.meeting, d.owner, d.pole].filter(Boolean).join(" "));

export function Decisions() {
  return (
    <ToastProvider>
      <Register />
    </ToastProvider>
  );
}

function Register() {
  const register = useDecisions();
  const [params, setParams] = useSearchParams();
  const [editing, setEditing] = useState<string | null>(null);
  const [limit, setLimit] = useState(BATCH);
  const title = useRef<HTMLHeadingElement>(null);

  const get = (name: string) => params.get(name) ?? "";
  const set = (name: string, value: string) => {
    setLimit(BATCH);
    setParams(
      (p) => {
        if (value) p.set(name, value);
        else p.delete(name);
        return p;
      },
      { replace: true },
    );
  };
  const q = get("q");
  const pole = get("pole");
  const person = get("person");
  const type = get("type");
  const status = (STATUSES.find((s) => s.valeur === get("status"))?.valeur ?? "current") as Status;

  const all = register.data?.decisions;
  const found = useMemo(() => {
    const words = plain(q).split(/\s+/).filter(Boolean);
    return (all ?? []).filter((d) => {
      if (status !== "all" && (status === "replaced") !== (d.superseded_by !== null)) return false;
      if (pole && String(d.pole_id ?? "none") !== pole) return false;
      if (person && String(d.owner_id ?? "none") !== person) return false;
      if (type && String(d.meeting_type_id ?? "") !== type) return false;
      if (words.length === 0) return true;
      const text = haystack(d);
      return words.every((w) => text.includes(w));
    });
  }, [all, q, pole, person, type, status]);

  const meetings = useMemo(() => {
    const byMeeting = new Map<number, Decision[]>();
    for (const d of found) byMeeting.set(d.recording_id, [...(byMeeting.get(d.recording_id) ?? []), d]);
    return [...byMeeting.values()];
  }, [found]);

  const filtered = Boolean(q || pole || person || type);
  const edited = all?.find((d) => d.key === editing) ?? null;

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <PageHeader
        titleRef={title}
        title="Décisions"
        breadcrumb={[{ libelle: "Agenda", to: "/agenda" }, { libelle: "Décisions" }]}
        lead="Ce que nous avons décidé ensemble, réunion après réunion : ce qui est consigné en séance et ce que disent les comptes rendus."
        actions={
          <Link to="/meetings" className={classesBouton("secondary", true)}>
            Types de réunions
          </Link>
        }
      />
      <LoadState query={register} what="Le registre des décisions">
        {register.data && (
          <>
            <div className="flex flex-col gap-3" data-help="decision-filters">
              <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
                <SearchInput label="Chercher une décision" placeholder="Chercher une décision" value={q} onChange={(e) => set("q", e.target.value)} className="w-full" />
                <Filter label="Pôle" every="Tous les pôles" none="Sans pôle" items={register.data.poles} value={pole} onChange={(v) => set("pole", v)} />
                <Filter label="Portée par" every="Portée par tout le monde" none="Sans porteur" items={register.data.people} value={person} onChange={(v) => set("person", v)} />
                <Filter label="Type de réunion" every="Toutes les réunions" items={register.data.meeting_types} value={type} onChange={(v) => set("type", v)} />
              </div>
              <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
                <SegmentedControl label="État des décisions" choix={STATUSES} valeur={status} onChange={(v) => set("status", v === "current" ? "" : v)} />
                <p role="status" className="m-0 text-secondaire text-texte-discret" data-testid="decision-count">
                  {found.length === 0 ? "Aucune décision" : `${found.length} ${found.length > 1 ? "décisions" : "décision"}`}
                </p>
              </div>
            </div>

            {meetings.length === 0 ? (
              filtered ? (
                <EmptyState
                  titre="Rien ne correspond"
                  phrase="Essaie un autre mot, ou relâche un filtre."
                  action={{ libelle: "Effacer les filtres", onClick: () => setParams({}, { replace: true }) }}
                />
              ) : (
                <EmptyState
                  titre={status === "replaced" ? "Aucune décision remplacée" : "Aucune décision pour l'instant"}
                  phrase={status === "replaced" ? "Quand une décision change, indique celle qui la remplace : l'ancienne se range ici." : "Consigne-les pendant une réunion : elles arrivent ici d'elles-mêmes."}
                />
              )
            ) : (
              <div className="flex flex-col gap-6" data-testid="decision-list">
                {meetings.slice(0, limit).map((decisions) => (
                  <MeetingBlock key={decisions[0]!.recording_id} decisions={decisions} onEdit={setEditing} />
                ))}
              </div>
            )}
            {meetings.length > limit && (
              <Button className="self-center" onClick={() => setLimit((n) => n + BATCH)}>
                Voir les réunions plus anciennes
              </Button>
            )}
            {edited && <EditDecision key={edited.key} d={edited} register={register.data} onClose={() => setEditing(null)} back={() => title.current} />}
          </>
        )}
      </LoadState>
    </div>
  );
}

function Filter({ label, every, none, items, value, onChange }: { label: string; every: string; none?: string; items: { id: number; name: string }[]; value: string; onChange: (v: string) => void }) {
  return (
    <SearchSelect
      etiquette={label}
      options={[{ valeur: "", libelle: every }, ...items.map((i) => ({ valeur: String(i.id), libelle: i.name })), ...(none ? [{ valeur: "none", libelle: none }] : [])]}
      valeur={value}
      onChoisir={onChange}
    />
  );
}

function MeetingBlock({ decisions, onEdit }: { decisions: Decision[]; onEdit: (key: string) => void }) {
  const first = decisions[0]!;
  return (
    <section aria-labelledby={`meeting-${first.recording_id}`}>
      <div className="mb-2 flex flex-wrap items-baseline gap-x-2.5 gap-y-0.5 px-1">
        <h2 id={`meeting-${first.recording_id}`} className="m-0 text-h3-carte font-black text-encre">
          <Link to={`/meetings/${first.recording_id}`} className={`break-words no-underline hover:underline ${FOCUS}`}>
            {first.meeting}
          </Link>
        </h2>
        <p className="m-0 text-secondaire text-texte-discret">{day(first.date)}</p>
      </div>
      <ul className="m-0 list-none divide-y divide-encre/7 rounded-carte bg-surface p-0 shadow-carte-douce">
        {decisions.map((d) => (
          <Row key={d.key} d={d} onEdit={onEdit} />
        ))}
      </ul>
    </section>
  );
}

function Row({ d, onEdit }: { d: Decision; onEdit: (key: string) => void }) {
  const old = d.superseded_by;
  return (
    <li className="flex items-start gap-4 px-5 py-4" data-testid="decision-row">
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <p className={`m-0 break-words text-courant font-bold ${old ? "text-texte-discret" : "text-encre"}`}>{d.subject}</p>
        {d.outcome && <p className="m-0 max-w-[75ch] whitespace-pre-line break-words text-courant text-encre-douce">{d.outcome}</p>}
        {old && (
          <p className="m-0 flex flex-wrap items-center gap-2 text-secondaire text-encre-douce">
            <Chip tone="warning">Remplacée</Chip>
            <span className="min-w-0 break-words">{old.subject ? `par « ${old.subject} »` : "par une décision d'une réunion que tu ne vois pas"}</span>
          </p>
        )}
        {(d.pole || d.owner) && (
          <div className="mt-1 flex flex-wrap items-center gap-x-3 gap-y-1.5 text-secondaire text-encre-douce">
            {d.pole && <PoleChip pole={poleFromKey(d.pole_key)} label={d.pole} />}
            {d.owner && (
              <span className="inline-flex items-center gap-1.5">
                <Avatar name={d.owner} size={20} /> {d.owner}
              </span>
            )}
          </div>
        )}
      </div>
      {d.can_write && (
        <button
          type="button"
          onClick={() => onEdit(d.key)}
          className={`-mr-2 -mt-2 inline-flex min-h-11 flex-none items-center rounded-full px-2 text-secondaire font-bold text-prune underline md:-mt-1 md:min-h-8 ${FOCUS}`}
        >
          Modifier <span className="sr-only">« {d.subject} »</span>
        </button>
      )}
    </li>
  );
}

const label = "text-libelle font-black text-encre";

function EditDecision({ d, register, onClose, back }: { d: Decision; register: DecisionRegister; onClose: () => void; back: () => HTMLElement | null }) {
  const titleId = useId();
  const save = useSaveDecision();
  const dismiss = useDismissDecision();
  const restore = useRestoreDecision();
  const toast = useToast();
  const others = register.decisions.filter((x) => x.key !== d.key);
  const [subject, setSubject] = useState(d.subject);
  const [outcome, setOutcome] = useState(d.outcome ?? "");
  const [owner, setOwner] = useState(String(d.owner_id ?? ""));
  const [pole, setPole] = useState(String(d.own_pole_id ?? ""));
  const start = others.find((x) => x.id !== null && x.id === d.superseded_by?.id)?.key ?? "";
  const [replacement, setReplacement] = useState(start);
  const [error, setError] = useState<{ text: string; field?: "subject" } | null>(null);
  const [gone, setGone] = useState(false);
  const busy = save.isPending || dismiss.isPending;
  // A replacement out of this person's sight is left alone.
  const hidden = d.superseded_by !== null && d.superseded_by.id === null;

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (busy) return;
    if (!subject.trim()) {
      setError({ text: "Dis en quelques mots ce qui a été décidé.", field: "subject" });
      document.getElementById(`${titleId}-subject`)?.focus();
      return;
    }
    setError(null);
    save.mutate(
      {
        d,
        change: { subject: subject.trim(), outcome: outcome.trim() || null, owner_id: owner ? Number(owner) : null, pole_id: pole ? Number(pole) : null },
        replacement: hidden ? undefined : (others.find((x) => x.key === replacement) ?? null),
      },
      {
        onSuccess: () => {
          toast("Décision enregistrée.");
          onClose();
        },
        onError: (x) => setError({ text: refusal(x) }),
      },
    );
  };

  const remove = () => {
    if (busy) return;
    dismiss.mutate(d, {
      onSuccess: (id) => {
        setGone(true);
        toast("Retirée du registre.", () => restore.mutate({ d, id }, { onError: (x) => toast(refusal(x)) }));
        onClose();
      },
      onError: (x) => setError({ text: refusal(x) }),
    });
  };

  return (
    <Tiroir titreId={titleId} onFermer={onClose} retour={gone ? back : undefined}>
      <form onSubmit={submit} noValidate className="flex min-h-full flex-col">
        <header className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-encre/7 bg-white px-6 pb-3 pt-[max(1rem,env(safe-area-inset-top))]">
          <h2 id={titleId} className="m-0 text-h2 font-black text-encre">
            Modifier la décision
          </h2>
          <Button onClick={onClose}>Fermer</Button>
        </header>
        <div className="flex flex-1 flex-col gap-5 px-6 py-5">
          <p className="m-0 text-secondaire text-texte-discret">
            {d.meeting}, {day(d.date)}
            {!d.id && ". Lue dans le compte rendu, qui ne change pas."}
          </p>
          <TextField
            id={`${titleId}-subject`}
            label="Décision"
            value={subject}
            maxLength={200}
            aria-required="true"
            onChange={(e) => setSubject(e.target.value)}
            erreur={error?.field === "subject" ? error.text : undefined}
          />
          <div className="flex flex-col gap-1.5">
            <label htmlFor={`${titleId}-outcome`} className={label}>
              Précisions
            </label>
            <textarea
              id={`${titleId}-outcome`}
              value={outcome}
              maxLength={2000}
              rows={4}
              onChange={(e) => setOutcome(e.target.value)}
              className="w-full rounded-champ border border-filet-champ bg-white px-3 py-2 text-courant text-encre focus:border-prune focus:outline-1 focus:outline-offset-0 focus:outline-prune"
            />
          </div>
          <SearchSelect
            etiquette="Portée par"
            etiquetteVisible={label}
            options={[{ valeur: "", libelle: "Personne en particulier" }, ...register.people.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
            valeur={owner}
            onChoisir={setOwner}
          />
          <SearchSelect
            etiquette="Pôle"
            etiquetteVisible={label}
            options={[
              { valeur: "", libelle: d.meeting_pole ? `Celui de la réunion (${d.meeting_pole})` : "Aucun" },
              ...register.poles.map((p) => ({ valeur: String(p.id), libelle: p.name })),
            ]}
            valeur={pole}
            onChoisir={setPole}
          />
          {hidden ? (
            <p className="m-0 text-secondaire text-texte-discret">Remplacée par une décision d'une réunion que tu ne vois pas.</p>
          ) : (
            <SearchSelect
              etiquette="Remplacée par"
              etiquetteVisible={label}
              options={[
                { valeur: "", libelle: "Toujours en vigueur" },
                ...others.map((x) => ({ valeur: x.key, libelle: `${x.subject} · ${day(x.date)}` })),
              ]}
              valeur={replacement}
              onChoisir={setReplacement}
            />
          )}
          {error && !error.field && (
            <p role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 font-bold text-ton-erreur">
              {error.text}
            </p>
          )}
        </div>
        <footer className="sticky bottom-0 flex flex-wrap items-center justify-between gap-3 border-t border-encre/7 bg-white px-6 pb-[max(1rem,env(safe-area-inset-bottom))] pt-4">
          <Button variant="primary" type="submit" aria-disabled={busy || undefined}>
            {save.isPending ? "Enregistrement…" : "Enregistrer"}
          </Button>
          <button type="button" onClick={remove} aria-disabled={busy || undefined} className={`inline-flex min-h-11 items-center text-secondaire font-bold text-texte-discret underline ${FOCUS}`}>
            Ce n'est pas une décision
          </button>
        </footer>
      </form>
    </Tiroir>
  );
}
