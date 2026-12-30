import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode, type RefObject } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import type { Tab } from "../../api/academy";
import type { Choice, WrittenDate } from "../../api/academyExperience";
import { Breadcrumb, SectionTabs, StackedSectionTabs } from "../../ui/Navigation";

// Ce que partagent le calendrier Semisto Experience et la page d'une date :
// les classes, le fil d'Ariane, les états d'accès, et le formulaire d'une date
// (`academio/experience_slots/_form` en v1), partagé par l'ouverture et l'édition.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const button = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline aria-disabled:opacity-60 ${focus}`;
export const card = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
export const ACCENT = "var(--color-pole-academy)";
const fieldClass = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const labelClass = "text-sm font-bold text-encre";
const helpClass = "m-0 text-sm text-texte-discret";

// Un lien de l'API : l'écran v2 par le routeur, l'écran v1 par un rechargement.
export function AppLink({ url, className, children, ...remainder }: { url: string; className?: string; children: ReactNode } & Record<string, unknown>) {
  if (url.startsWith("/app/")) {
    return (
      <Link to={url.slice(4) || "/"} className={className} {...remainder}>
        {children}
      </Link>
    );
  }
  return (
    <a href={url} className={className} {...remainder}>
      {children}
    </a>
  );
}

// Les onglets de l'Academy, puis les volets de Semisto Experience (`actif` : le volet de la page).
export function Tabs({ onglets: tabs, under, volets: panes, actif: active }: { onglets: Tab[]; under: Tab[]; volets: Tab[]; actif: string }) {
  const to = (list: Tab[], key: string) =>
    list.map((o) => ({ key: o.cle, label: o.libelle, url: o.url, current: o.cle === key }));
  return (
    <div className="flex flex-col gap-3">
      <StackedSectionTabs
        primary={{ label: "Sections de l'Academy", items: to(tabs, "activities") }}
        secondary={{ label: "Activités", items: to(under, "experience") }}
      />
      <SectionTabs
        label="Semisto Experience"
        size="sm"
        items={panes.map((v) => ({ key: v.cle, label: v.libelle, url: v.url, current: v.cle === active }))}
      />
    </div>
  );
}

export function Ariane({ breadcrumbs }: { breadcrumbs: { libelle: string; to?: string }[] }) {
  return <Breadcrumb items={breadcrumbs.map((m) => ({ libelle: m.libelle, to: m.to }))} />;
}

export function BookedAccess() {
  return (
    <div role="alert" className={`${card} p-6`}>
      <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
      <p className="mb-0 mt-2 text-encre-douce">L'Academy est réservée aux personnes qui en ont l'accès dans ce hub. Demande-le à un·e admin du hub.</p>
    </div>
  );
}

export function LoadingError({ quoi: what, retry }: { quoi: string; retry: () => void }) {
  return (
    <div role="alert" className="flex flex-wrap items-center gap-3">
      <p className="m-0">Impossible de charger {what}.</p>
      <button type="button" onClick={retry} className={`${button} bg-encre text-white`}>
        Réessayer
      </button>
    </div>
  );
}

// Les messages du serveur (422 `invalid`), sinon une phrase générique.
export function errorMessages(e: unknown, defaultValue: string): string[] {
  const messages = e instanceof ApiError ? (e.details as { error?: { messages?: string[] } }).error?.messages : undefined;
  return messages?.length ? messages : [defaultValue];
}

export const hours = (start: string, end: string) => `${start} – ${end}`;

export const uppercase = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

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

export type DateValues = {
  date: string;
  debut: string;
  fin: string;
  type_id: number | null;
  lieu_id: number | null;
  theme: string;
  date_limite: string;
  notes: string;
  fermee: boolean;
};

type FormProps = {
  depart: DateValues;
  types: Choice[];
  lieux: Choice[];
  // Fermer ou rouvrir la date : seulement en édition, sur une date tenue à la main.
  fermable: boolean;
  libelle: string;
  enregistrer: string;
  inProgress: boolean;
  envoyer: (d: WrittenDate) => void;
  erreurs: string[];
  secondary?: ReactNode;
};

export function DateForm({ depart: departure, types, lieux: venues, fermable: closable, libelle: labelText, enregistrer: save, inProgress, envoyer: send, erreurs: errors, secondary }: FormProps) {
  const [v, setV] = useState(departure);
  const [missing, setMissing] = useState<string | null>(null);
  const prefix = useId();
  const fields = useRef<Record<string, HTMLInputElement | null>>({});
  const update = (fields: Partial<DateValues>) => setV((x) => ({ ...x, ...fields }));

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (inProgress) return;
    // La date et les heures sont obligatoires : le premier champ vide reçoit le focus.
    const empty = (["date", "debut", "fin"] as const).find((k) => !v[k].trim());
    setMissing(empty ?? null);
    if (empty) {
      fields.current[empty]?.focus();
      return;
    }
    send({
      date: v.date,
      start_time: v.debut,
      end_time: v.fin,
      training_type_id: v.type_id,
      training_location_id: v.lieu_id,
      theme: v.theme,
      proposals_deadline: v.date_limite,
      notes: v.notes,
      ...(closable ? { status: v.fermee ? "closed" : "open" } : {}),
    });
  };

  const required = (key: "date" | "debut" | "fin", label: string, type: "date" | "time") => {
    const id = `${prefix}-${key}`;
    return (
      <Field id={id} label={label}>
        <input
          ref={(el) => {
            fields.current[key] = el;
          }}
          id={id}
          type={type}
          required
          aria-required="true"
          aria-invalid={missing === key || undefined}
          aria-describedby={missing === key ? `${id}-erreur` : undefined}
          value={v[key]}
          onChange={(e) => update({ [key]: e.target.value })}
          className={fieldClass}
        />
        {missing === key && (
          <p id={`${id}-erreur`} className="m-0 text-sm font-bold text-alerte">
            {label} : à remplir.
          </p>
        )}
      </Field>
    );
  };

  return (
    <form onSubmit={submit} noValidate aria-label={labelText} className="flex flex-col gap-5">
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-[11rem_8rem_8rem]">
        {required("date", "Date", "date")}
        {required("debut", "Début", "time")}
        {required("fin", "Fin", "time")}
      </div>
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
        <Field id={`${prefix}-lieu`} label="Lieu">
          <select
            id={`${prefix}-lieu`}
            value={v.lieu_id ?? ""}
            onChange={(e) => update({ lieu_id: e.target.value ? Number(e.target.value) : null })}
            className={fieldClass}
          >
            <option value="">Lieu à préciser</option>
            {venues.map((l) => (
              <option key={l.id} value={l.id}>
                {l.nom}
              </option>
            ))}
          </select>
        </Field>
        {types.length > 1 && (
          <Field id={`${prefix}-type`} label="Type d'activité">
            <select id={`${prefix}-type`} value={v.type_id ?? ""} onChange={(e) => update({ type_id: Number(e.target.value) })} className={fieldClass}>
              {types.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.nom}
                </option>
              ))}
            </select>
          </Field>
        )}
      </div>
      <Field id={`${prefix}-theme`} label="Thème de saison" indice="Une piste pour les formateur·rices, pas une obligation.">
        <input
          id={`${prefix}-theme`}
          placeholder="Greffe, taille d'hiver, semis…"
          value={v.theme}
          onChange={(e) => update({ theme: e.target.value })}
          aria-describedby={`${prefix}-theme-aide`}
          className={fieldClass}
        />
      </Field>
      <div className="sm:w-60">
        <Field id={`${prefix}-limite`} label="Propositions jusqu'au" indice="Vide : trois mois avant la date.">
          <input
            id={`${prefix}-limite`}
            type="date"
            value={v.date_limite}
            onChange={(e) => update({ date_limite: e.target.value })}
            aria-describedby={`${prefix}-limite-aide`}
            className={fieldClass}
          />
        </Field>
      </div>
      <Field id={`${prefix}-notes`} label="Notes" indice="Pour l'équipe : contraintes du lieu, idées, contacts.">
        <textarea
          id={`${prefix}-notes`}
          rows={2}
          value={v.notes}
          onChange={(e) => update({ notes: e.target.value })}
          aria-describedby={`${prefix}-notes-aide`}
          className={`${fieldClass} py-2`}
        />
      </Field>
      {closable && (
        <div className="flex flex-col gap-0.5">
          <label htmlFor={`${prefix}-fermee`} className="inline-flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-encre">
            <input
              id={`${prefix}-fermee`}
              type="checkbox"
              checked={v.fermee}
              onChange={(e) => update({ fermee: e.target.checked })}
              aria-describedby={`${prefix}-fermee-aide`}
              className={`h-5 w-5 flex-none accent-prune ${focus}`}
            />
            Fermer cette date
          </label>
          <p id={`${prefix}-fermee-aide`} className={`${helpClass} pl-8`}>
            Elle n'est plus proposée aux formateur·rices, mais reste dans le calendrier.
          </p>
        </div>
      )}
      {errors.length > 0 && (
        <div role="alert" className="rounded-xl border border-alerte/30 bg-tuile-rose p-3 text-ton-erreur">
          <p className="m-0 font-bold">La date n'est pas enregistrée.</p>
          <ul className="mb-0 mt-1 pl-5">
            {errors.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={inProgress || undefined} className={`${button} bg-encre text-white`}>
          {inProgress ? "Enregistrement…" : save}
        </button>
        {secondary}
      </div>
    </form>
  );
}

// Un refus du serveur, à côté du geste qui l'a provoqué.
export function Refusal({ id, children }: { id?: string; children: ReactNode }) {
  return (
    <p id={id} role="alert" className="m-0 basis-full font-bold text-encre">
      {children}
    </p>
  );
}

type PanePage = { onglets: Tab[]; sous_onglets: Tab[]; volets: Tab[] };

type FrameProps = {
  titre: string;
  breadcrumb: string;
  // Une page sous un volet (un fil sous Messages) : le volet dans le fil d'Ariane.
  parent?: { libelle: string; to: string };
  actif: string;
  quoi: string;
  // `null` tant que le profil n'est pas lu, `false` sans la lentille academio.
  lentille: boolean | null;
  query: { data?: PanePage; isPending: boolean; isError: boolean; error: unknown; refetch: () => Promise<unknown> };
  annonce: string;
  titleRef: RefObject<HTMLHeadingElement | null>;
  action?: ReactNode;
  subtitle?: ReactNode;
  children: ReactNode;
};

// Le cadre des volets de réglage (formateur·rices, convention, répartition) :
// fil d'Ariane, titre, annonce, onglets, et les états d'accès et de chargement.
export function PaneFrame({ titre: title, breadcrumb, parent, actif: active, quoi: what, lentille: lens, query, annonce: announcement, titleRef, action, subtitle, children }: FrameProps) {
  const refuse = lens === false || (query.error instanceof ApiError && query.error.status === 403);
  const p = query.data;
  return (
    <div className="flex max-w-page flex-col gap-6">
      <Ariane
        breadcrumbs={[
          { libelle: "Academy", to: "/academy" },
          { libelle: "Experience", to: "/academy/experience" },
          ...(parent ? [parent] : []),
          { libelle: breadcrumb },
        ]}
      />
      <header className="flex flex-wrap items-end justify-between gap-4">
        <h1 ref={titleRef} tabIndex={-1} className="m-0 text-[clamp(1.75rem,6vw,2.6rem)] font-black leading-tight focus:outline-none">
          {title}
        </h1>
        {p && !refuse && action}
      </header>
      {p && !refuse && subtitle}
      {/* Vide, la ligne ne prend pas de place mais reste dans l'arbre : un lecteur
          d'écran n'annonce un role=status que s'il y était avant son texte. */}
      <p role="status" className="m-0 font-bold text-encre empty:sr-only">
        {announcement}
      </p>
      {refuse ? (
        <BookedAccess />
      ) : query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement {what}…
        </p>
      ) : query.isError && !p ? (
        <LoadingError quoi={what} retry={() => void query.refetch().then(() => titleRef.current?.focus())} />
      ) : p ? (
        <>
          <Tabs onglets={p.onglets} under={p.sous_onglets} volets={p.volets} actif={active} />
          {children}
        </>
      ) : null}
    </div>
  );
}

// Le focus voulu après un geste et le rechargement qui suit : l'élément `id`,
// seulement si le focus s'est perdu (sur BODY, ou sur un nœud retiré).
export function useFocusAfter(dependencies: unknown[]) {
  const target = useRef<string | null>(null);
  const [tour, setTour] = useState(0);
  useEffect(() => {
    const id = target.current;
    if (!id) return;
    const el = document.getElementById(id);
    if (!el) return;
    const active = document.activeElement;
    if (!active || active === document.body || !active.isConnected) el.focus();
    target.current = null;
  }, [tour, ...dependencies]); // eslint-disable-line react-hooks/exhaustive-deps
  return (id: string) => {
    target.current = id;
    setTour((t) => t + 1);
  };
}
