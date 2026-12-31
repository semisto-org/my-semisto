import { useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../../api/client";
import { useSavePromoCode, usePromoCodeRecord, useDeletePromoCode, type PromoCodeRecord } from "../../../api/academyIdeas";
import { MultipleSearchField } from "../newSession/SearchField";
import { button as buttonClass, card as cardClass, ChromeLens, focus } from "../lens/Chrome";

// Academy › Réglages › Codes promo › créer un code ou le modifier, d'après l'écran
// v1 `/academio/promo_codes/:id/edit` : le code, son libellé, la façon de réduire
// (prix final, pourcentage ou montant retiré), les activités où il s'applique
// (toutes si aucune n'est choisie), la validité, le plafond d'utilisations et
// l'état. Tout s'enregistre d'un bouton (POST ou PATCH /academio/promo_codes) et
// ramène à la liste, qui annonce l'enregistrement. Un code déjà servi ne se supprime
// pas (les inscriptions le citent) : on le désactive.

const LIST = "/academy/settings/promo-codes";
const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const labelClass = "text-sm font-bold text-encre";
const helpClass = "m-0 text-xs text-texte-discret";

type Kind = "percent" | "amount" | "price";
const KINDS: { key: Kind; label: string }[] = [
  { key: "price", label: "Prix final" },
  { key: "percent", label: "Pourcentage de réduction" },
  { key: "amount", label: "Montant retiré" },
];

export function PromoCodePage() {
  const parameter = useParams().id;
  const id = parameter === undefined ? null : Number(parameter);

  return (
    <ChromeLens<PromoCodeRecord>
      tab="settings"
      subtab="promo_codes"
      thread={[
        { label: "Réglages" },
        { label: "Codes promo", to: LIST },
        { label: id === null ? "Nouveau code" : "Modifier le code" },
      ]}
      // eslint-disable-next-line react-hooks/rules-of-hooks
      query={(active) => usePromoCodeRecord(id, active)}
      load="Chargement du code…"
      failure="Impossible de charger le code."
      notFound="Ce code n'est pas parmi les codes promo de ce hub."
    >
      {(d) => (
        <>
          <h2 className="m-0 break-words font-mono text-[clamp(1.6rem,4vw,2.2rem)] font-black leading-tight text-encre">{d.code ? d.code.code : "Nouveau code promo"}</h2>
          <Form key={d.code?.id ?? "nouveau"} d={d} />
          {d.code && <Deletion d={d} />}
        </>
      )}
    </ChromeLens>
  );
}

function Field({ id, label, hint: index, error, children }: { id: string; label: string; hint?: string; error?: string; children: ReactNode }) {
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
      {error && (
        <p id={`${id}-erreur`} className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}

const integer = (s: string) => /^\d+$/.test(s.trim());
const amount = (s: string) => /^\d+([.,]\d{1,2})?$/.test(s.trim());

function Form({ d }: { d: PromoCodeRecord }) {
  const c = d.code;
  const [code, setCode] = useState(c?.code ?? "");
  const [label, setLabel] = useState(c?.label ?? "");
  const [kind, setKind] = useState<Kind>(c?.kind ?? "price");
  const [percentage, setPercentage] = useState(c?.percentage ?? "");
  const [euros, setEuros] = useState(c ? (c.kind === "price" ? c.target_price : c.removed_amount) : "");
  const [activities, setActivities] = useState<number[]>(c?.activities ?? []);
  const [from, setFrom] = useState(c?.from ?? "");
  const [to, setTo] = useState(c?.until ?? "");
  const [cap, setCap] = useState(c?.max_uses ?? "");
  const [active, setActive] = useState(c ? c.active : true);
  const [fieldErrors, setFieldErrors] = useState<Record<string, string>>({});
  const [errors, setErrors] = useState<string[]>([]);
  const refs = useRef<Record<string, HTMLInputElement | null>>({});
  const errorRef = useRef<HTMLDivElement>(null);
  const save = useSavePromoCode(c?.id ?? null);
  const navigate = useNavigate();

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    setErrors([]);
    const mistakes: [string, string][] = [];
    if (!code.trim()) mistakes.push(["code", "Donne un code, par exemple PRINTEMPS25."]);
    if (kind === "percent" && !(integer(percentage) && Number(percentage) >= 1 && Number(percentage) <= 100))
      mistakes.push(["pourcentage", "Le pourcentage est un nombre entier entre 1 et 100."]);
    if (kind !== "percent" && !amount(euros)) mistakes.push(["euros", kind === "price" ? "Le prix final est un montant en euros, par exemple 790 ou 790,50." : "Le montant retiré est un montant en euros, par exemple 50 ou 50,50."]);
    if (cap.trim() && !integer(cap)) mistakes.push(["plafond", "Le plafond est un nombre entier d'utilisations."]);
    if (from && to && to < from) mistakes.push(["au", "La fin ne peut pas précéder le début."]);
    setFieldErrors(Object.fromEntries(mistakes));
    // Le focus va au premier champ fautif, dans l'ordre de l'écran.
    if (mistakes.length) return refs.current[mistakes[0]![0]]?.focus();
    save.mutate(
      {
        code: code.trim(),
        label: label.trim(),
        discount_kind: kind,
        percent_off: kind === "percent" ? percentage.trim() : "",
        amount_euros: kind === "percent" ? "" : euros.trim(),
        starts_on: from,
        ends_on: to,
        max_uses: cap.trim(),
        active: active,
        activity_ids: activities,
      },
      {
        onSuccess: () => navigate(LIST, { state: { announcement: c ? "Code promo mis à jour." : "Code promo créé." } }),
        onError: (err) => {
          const messages = err instanceof ApiError ? (err.details as { error?: { messages?: string[] } }).error?.messages : undefined;
          setErrors(messages?.length ? messages : ["L'enregistrement n'a pas abouti. Ce que tu as saisi est gardé, réessaie."]);
          window.requestAnimationFrame(() => errorRef.current?.focus());
        },
      },
    );
  };

  const described = (id: string, index: boolean) => [index && `${id}-aide`, fieldErrors[id.replace("code-", "")] && `${id}-erreur`].filter(Boolean).join(" ") || undefined;
  const invalid = (key: string) => (fieldErrors[key] ? true : undefined);
  const cleared = (key: string) => setFieldErrors((e) => ({ ...e, [key]: "" }));

  return (
    <form onSubmit={send} noValidate aria-label={c ? "Modifier le code promo" : "Nouveau code promo"} className={`${cardClass} flex max-w-2xl flex-col gap-5 p-4 sm:p-6`}>
      {errors.length > 0 && (
        <div ref={errorRef} tabIndex={-1} role="alert" className={`rounded-lg border border-alerte/30 bg-tuile-rose p-3 text-sm text-ton-erreur ${focus}`}>
          <p className="m-0 font-bold">Le code n'est pas enregistré.</p>
          <ul className="m-0 mt-1 pl-5">
            {errors.map((m) => (
              <li key={m}>{m}</li>
            ))}
          </ul>
        </div>
      )}

      <div className="grid gap-4 sm:grid-cols-2">
        <Field id="code-code" label="Code" error={fieldErrors.code || undefined}>
          <input
            ref={(el) => {
              refs.current.code = el;
            }}
            id="code-code"
            value={code}
            onChange={(e) => {
              setCode(e.target.value);
              cleared("code");
            }}
            required
            aria-required="true"
            aria-invalid={invalid("code")}
            aria-describedby={described("code-code", false)}
            autoComplete="off"
            className={`${fieldClass} font-mono uppercase`}
          />
        </Field>
        <Field id="code-libelle" label="Libellé" hint="Pour s'y retrouver ; jamais montré au public.">
          <input id="code-libelle" value={label} onChange={(e) => setLabel(e.target.value)} aria-describedby="code-libelle-aide" autoComplete="off" className={fieldClass} />
        </Field>
      </div>

      <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0">
        <legend className={`${labelClass} mb-1 p-0`}>Ce que le code fait</legend>
        <div className="flex flex-wrap gap-x-5">
          {KINDS.map((g) => (
            <label key={g.key} htmlFor={`code-genre-${g.key}`} className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-[15px] text-encre">
              <input id={`code-genre-${g.key}`} type="radio" name="genre" checked={kind === g.key} onChange={() => setKind(g.key)} className={`h-5 w-5 ${focus}`} />
              {g.label}
            </label>
          ))}
        </div>
      </fieldset>

      {kind === "percent" ? (
        <Field id="code-pourcentage" label="Pourcentage" hint="Entier, de 1 à 100." error={fieldErrors.percentage || undefined}>
          <input
            ref={(el) => {
              refs.current.percentage = el;
            }}
            id="code-pourcentage"
            inputMode="numeric"
            value={percentage}
            onChange={(e) => {
              setPercentage(e.target.value);
              cleared("pourcentage");
            }}
            aria-invalid={invalid("pourcentage")}
            aria-describedby={described("code-pourcentage", true)}
            className={fieldClass}
          />
        </Field>
      ) : (
        <Field
          id="code-euros"
          label={kind === "price" ? "Prix final (euros)" : "Montant retiré (euros)"}
          hint={kind === "price" ? "Le prix que paie la personne, quel que soit le tarif." : "Retiré du tarif choisi."}
          error={fieldErrors.euros || undefined}
        >
          <input
            ref={(el) => {
              refs.current.euros = el;
            }}
            id="code-euros"
            inputMode="decimal"
            value={euros}
            onChange={(e) => {
              setEuros(e.target.value);
              cleared("euros");
            }}
            aria-invalid={invalid("euros")}
            aria-describedby={described("code-euros", true)}
            className={fieldClass}
          />
        </Field>
      )}

      <MultipleSearchField
        label="Activités concernées"
        help="Aucune activité choisie : le code vaut pour toutes les activités."
        options={d.offerable_activities.map((a) => ({ id: a.id, label: a.name }))}
        field_values={activities}
        onChange={setActivities}
        placeholder="Chercher une activité…"
        testid="activites"
      />

      <div className="grid gap-4 sm:grid-cols-3">
        <Field id="code-du" label="Valable dès le">
          <input id="code-du" type="date" value={from} onChange={(e) => setFrom(e.target.value)} className={fieldClass} />
        </Field>
        <Field id="code-au" label="Jusqu'au" error={fieldErrors.until || undefined}>
          <input
            ref={(el) => {
              refs.current.until = el;
            }}
            id="code-au"
            type="date"
            value={to}
            onChange={(e) => {
              setTo(e.target.value);
              cleared("au");
            }}
            aria-invalid={invalid("au")}
            aria-describedby={described("code-au", false)}
            className={fieldClass}
          />
        </Field>
        <Field id="code-plafond" label="Utilisations maximum" hint="Vide : sans plafond." error={fieldErrors.cap || undefined}>
          <input
            ref={(el) => {
              refs.current.cap = el;
            }}
            id="code-plafond"
            inputMode="numeric"
            value={cap}
            onChange={(e) => {
              setCap(e.target.value);
              cleared("plafond");
            }}
            aria-invalid={invalid("plafond")}
            aria-describedby={described("code-plafond", true)}
            className={fieldClass}
          />
        </Field>
      </div>

      <label htmlFor="code-actif" className="inline-flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-encre">
        <input id="code-actif" type="checkbox" checked={active} onChange={(e) => setActive(e.target.checked)} className={`h-5 w-5 flex-none ${focus}`} />
        Code actif
      </label>

      <div className="flex flex-wrap items-center gap-3 border-t border-encre/10 pt-4">
        <button type="submit" aria-disabled={save.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {save.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={LIST} className={`inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`}>
          Annuler
        </Link>
        <p role="status" className="sr-only">
          {save.isPending ? "Enregistrement du code…" : ""}
        </p>
      </div>
    </form>
  );
}

function Deletion({ d }: { d: PromoCodeRecord }) {
  const c = d.code!;
  const [open, setOpen] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const remove = useDeletePromoCode(c.id);
  const navigate = useNavigate();

  if (!c.deletable) {
    return (
      <p className="m-0 max-w-2xl border-t border-encre/10 pt-4 text-sm text-encre-douce">
        {d.uses === 1 ? "Ce code a déjà servi une fois" : `Ce code a déjà servi ${d.uses} fois`} : les inscriptions le citent, il ne peut pas être supprimé. Décoche « Code actif » pour qu'il ne serve plus.
      </p>
    );
  }

  const confirm = () => {
    if (remove.isPending) return;
    setError(null);
    remove.mutate(undefined, {
      onSuccess: () => navigate(LIST, { state: { announcement: "Code promo supprimé." } }),
      onError: (err) => setError(err instanceof ApiError && err.code === "promo_code_in_use" ? "Ce code a servi entre-temps : il ne peut plus être supprimé, désactive-le." : "La suppression n'a pas abouti. Réessaie."),
    });
  };

  return (
    <div className="flex max-w-2xl flex-col items-end gap-3 border-t border-encre/10 pt-4">
      {!open ? (
        <button
          ref={trigger}
          type="button"
          onClick={() => {
            setOpen(true);
            window.requestAnimationFrame(() => title.current?.focus());
          }}
          className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
        >
          Supprimer
        </button>
      ) : (
        <section aria-labelledby="supprimer-code-titre" className="w-full rounded-xl border border-alerte/30 bg-tuile-rose p-4">
          <h2 id="supprimer-code-titre" ref={title} tabIndex={-1} className="m-0 break-words text-lg font-black text-encre focus:outline-none">
            Supprimer le code « {c.code} » ?
          </h2>
          <p className="mb-3 mt-1 text-encre">Le code n'a jamais servi. Il ne pourra pas être récupéré.</p>
          {error && (
            <p role="alert" className="mb-3 mt-0 font-bold text-ton-erreur">
              {error}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={confirm} aria-disabled={remove.isPending || undefined} className={`${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}>
              {remove.isPending ? "Suppression…" : "Supprimer le code"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOpen(false);
                setError(null);
                window.requestAnimationFrame(() => trigger.current?.focus());
              }}
              className={`${buttonClass} border border-encre/20 text-encre`}
            >
              Annuler
            </button>
          </div>
        </section>
      )}
    </div>
  );
}
