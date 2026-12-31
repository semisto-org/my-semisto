import { useEffect, useId, useState, type FormEvent } from "react";
import type { PackFields, Pack, PricePage } from "../../api/academyPrice";
import { euros } from "./SessionHeader";
import { help as helpClass, Block, button as buttonClass, Field, field as fieldClass, danger, subtle as subtleClass, AMOUNT_ERROR, labelClass, Done, focus, readNumber, main as mainClass, Refusal, secondary as secondaryClass, check, toField, type Act, type Errors } from "./PriceShared";

// Les packs d'inscription d'une session, d'après la section « Packs » de l'écran
// v1 `trainings#edit` (`participant_lists/training_packs/_pack`) : un lot de
// tarifs vendu à prix groupé, au choix de la personne qui s'inscrit. L'état
// d'abord (prix, acompte, économie, composition, ventes, sélections), l'édition
// derrière « Modifier le pack ».

// Ce que la v1 dit après chaque geste (`flash.training_packs`, `flash.registration_packs`).
const CREATED = "Pack d'inscription créé.";
const HAS_DAY = "Pack d'inscription mis à jour.";
const DELETED = "Pack d'inscription supprimé.";
const SELECTION_ADDED = "Pack ajouté au participant.";
const SELECTION_REMOVED = "Sélection de pack retirée.";

const NAME_ERROR = "Indique le nom du pack.";
const PEOPLE_ERROR = "Indique un nombre entier de personnes, au moins 1.";
const QUANTITY_ERROR = "Indique un nombre entier, 0 pour ne pas inclure ce tarif.";

const people = (n: number) => (n > 1 ? `${n} personnes` : `${n} personne`);
const selections = (n: number) => (n === 0 ? "Aucune sélection" : n === 1 ? "1 sélection" : `${n} sélections`);

type Echos = (key: string) => { refusal: string | null; ok: string };

// Pose le focus sur l'élément `id` au rendu suivant (une question qui apparaît,
// un bouton qui revient).
const focusOn = (id: string) => requestAnimationFrame(() => document.getElementById(id)?.focus());

export function PackBlock({ page, busy, can_act: act, echos }: { page: PricePage; busy: boolean; can_act: Act; echos: Echos }) {
  const [open, setOpen] = useState(false);
  const creation = echos("pack-nouveau");
  const block = echos("packs");
  return (
    <Block
      id="prix-packs"
      title="Packs d'inscription"
      header={
        <button id="pack-nouveau-bouton" type="button" aria-expanded={open} aria-controls="pack-nouveau" onClick={() => setOpen((o) => !o)} className={mainClass}>
          Nouveau pack
        </button>
      }
    >
      <Done message={creation.ok || block.ok} />
      <Refusal message={block.refusal} />
      {open && (
        <div id="pack-nouveau" className="rounded-xl border border-encre/10 p-3">
          <FormPack
            page={page}
            busy={busy}
            buttonLabel="Créer le pack"
            refusal={creation.refusal}
            onSend={(fields) => act({ gesture: "pack", fields: fields }, CREATED, "pack-nouveau", "pack-nouveau-bouton", () => setOpen(false))}
            onCancel={() => {
              setOpen(false);
              focusOn("pack-nouveau-bouton");
            }}
          />
        </div>
      )}
      {page.packs.length === 0 ? (
        <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">Aucun pack sur cette formation.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-4 p-0">
          {page.packs.map((p) => (
            <PackCard key={p.id} pack={p} page={page} busy={busy} can_act={act} echos={echos(`pack-${p.id}`)} />
          ))}
        </ul>
      )}
    </Block>
  );
}

// Créer ou corriger un pack. Avec un seul tarif, la composition se dit en
// personnes (un Duo = 2) ; avec plusieurs, une quantité par tarif ; sans tarif,
// pas de composition (comme la v1).
function FormPack({
  page,
  pack,
  busy,
  buttonLabel,
  refusal,
  onSend,
  onCancel,
}: {
  page: PricePage;
  pack?: Pack;
  busy: boolean;
  buttonLabel: string;
  refusal: string | null;
  onSend: (fields: PackFields) => void;
  onCancel: () => void;
}) {
  const ids = useId();
  const rates = page.pack_rates;
  const initialQuantity = (category: number) => pack?.composition.find((c) => c.category_id === category)?.quantity ?? 0;
  const [name, setName] = useState(pack?.name ?? "");
  const [price, setPrice] = useState(toField(pack?.price_cents ?? 0));
  const [deposit, setDeposit] = useState(toField(pack?.deposit_cents ?? 0));
  // Comme la v1 : à la création, le nombre de personnes au prix de base (2 par
  // défaut) ; à l'édition, en personnes avec un seul tarif, sinon par tarif.
  const first = rates[0];
  const byPeople = rates.length === 1 || (!pack && rates.length > 0);
  const [quantities, setQuantities] = useState<Record<number, string>>(() =>
    Object.fromEntries(rates.map((t, i) => [t.category_id, String(pack ? initialQuantity(t.category_id) : i === 0 ? 2 : 0)])),
  );
  const [errors, setErrors] = useState<Errors>({});
  const id = (name: string) => `${ids}-${name}`;
  const sent = byPeople ? rates.slice(0, 1) : rates;
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (busy) return;
    const [p, a] = [readNumber(price), readNumber(deposit)];
    const minimum = pack ? 0 : 1;
    const validQuantity = (t: string) => /^\d+$/.test(t.trim()) && Number(t) >= minimum;
    const found = check([
      [id("nom"), name.trim() ? null : NAME_ERROR],
      [id("prix"), p === null ? AMOUNT_ERROR : null],
      [id("acompte"), a === null ? AMOUNT_ERROR : null],
      ...sent.map((t): [string, string | null] => [
        id(`q-${t.category_id}`),
        validQuantity(quantities[t.category_id] ?? "") ? null : byPeople && !pack ? PEOPLE_ERROR : QUANTITY_ERROR,
      ]),
    ]);
    setErrors(found);
    if (Object.keys(found).length || p === null || a === null) return;
    const items = Object.fromEntries(sent.map((t) => [String(t.category_id), Number(quantities[t.category_id])]));
    onSend({ name: name.trim(), price_euros: p, deposit_euros: a, ...(sent.length ? { items } : {}) });
  };
  const correct = (key: string, set: (v: string) => void) => (v: string) => {
    set(v);
    if (errors[key]) setErrors(({ [key]: _, ...remainder }) => remainder);
  };
  const quantity = (category: number) => correct(id(`q-${category}`), (v) => setQuantities((q) => ({ ...q, [category]: v })));
  return (
    <form onSubmit={send} noValidate aria-label={pack ? `Modifier le pack ${pack.name}` : "Nouveau pack"} className="grid gap-3 sm:grid-cols-[minmax(0,2fr)_repeat(3,minmax(0,1fr))]">
      <Field id={id("nom")} label="Nom du pack" value={name} onChange={correct(id("nom"), setName)} error={errors[id("nom")]} placeholder={pack ? undefined : "Pack famille"} />
      <Field id={id("prix")} label="Prix groupé (€)" inputMode="decimal" value={price} onChange={correct(id("prix"), setPrice)} error={errors[id("prix")]} />
      <Field id={id("acompte")} label="Acompte (€)" inputMode="decimal" value={deposit} onChange={correct(id("acompte"), setDeposit)} error={errors[id("acompte")]} />
      {byPeople && first && (
        <Field
          id={id(`q-${first.category_id}`)}
          label="Nombre de personnes"
          inputMode="numeric"
          value={quantities[first.category_id] ?? ""}
          onChange={quantity(first.category_id)}
          error={errors[id(`q-${first.category_id}`)]}
        />
      )}
      {!byPeople && rates.length > 0 && (
        <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0 sm:col-span-4" aria-describedby={`${ids}-aide`}>
          <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">Tarifs inclus</legend>
          <div className="grid gap-3 sm:grid-cols-3">
            {rates.map((t) => (
              <Field
                key={t.category_id}
                id={id(`q-${t.category_id}`)}
                label={`${t.label} · ${euros(t.price_cents)}`}
                inputMode="numeric"
                value={quantities[t.category_id] ?? ""}
                onChange={quantity(t.category_id)}
                error={errors[id(`q-${t.category_id}`)]}
              />
            ))}
          </div>
          <p id={`${ids}-aide`} className={helpClass}>
            Quantité de chaque tarif comprise dans le pack (0 = non inclus).
          </p>
        </fieldset>
      )}
      {rates.length === 0 && pack && <p className={`${helpClass} sm:col-span-4`}>Fixe d'abord le prix de la formation pour composer un pack.</p>}
      <div className="flex flex-col gap-2 sm:col-span-4">
        <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
          <button type="submit" aria-disabled={busy} className={mainClass}>
            {buttonLabel}
          </button>
          <button type="button" onClick={onCancel} className={`${buttonClass} text-encre-douce hover:bg-survol-liste`}>
            Annuler
          </button>
        </div>
        <Refusal message={refusal} />
      </div>
    </form>
  );
}

function PackCard({ pack, page, busy, can_act: act, echos }: { pack: Pack; page: PricePage; busy: boolean; can_act: Act; echos: { refusal: string | null; ok: string } }) {
  const [editing, setEditing] = useState(false);
  const [confirmed, setConfirmed] = useState<"pack" | number | null>(null);
  const [participant, setParticipant] = useState("");
  const ids = useId();
  const key = `pack-${pack.id}`;
  const title = `pack-titre-${pack.id}`;
  const toggle = `pack-modifier-${pack.id}`;
  const remove = `pack-supprimer-${pack.id}`;
  const question = `${ids}-question`;
  useEffect(() => {
    if (confirmed === null) return;
    const r = requestAnimationFrame(() => document.getElementById(question)?.focus());
    return () => cancelAnimationFrame(r);
  }, [confirmed, question]);

  const composition =
    pack.composition.length === 0
      ? null
      : page.pack_rates.length === 1
        ? [people(pack.places), pack.instead_of_cents > 0 ? `au lieu de ${euros(pack.instead_of_cents)}` : null].filter(Boolean).join(" · ")
        : pack.composition.map((c) => `${c.quantity} × ${c.label}`).join(" · ");
  const add = (e: FormEvent) => {
    e.preventDefault();
    if (busy || !participant) return;
    act({ gesture: "selection", id: pack.id, participant_id: Number(participant) }, SELECTION_ADDED, key, title, () => setParticipant(""));
  };
  const cancelConfirmation = () => {
    const back = confirmed === "pack" ? remove : `pack-${pack.id}-retirer-${confirmed}`;
    setConfirmed(null);
    focusOn(back);
  };

  return (
    <li aria-labelledby={title} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-fond-vide/40 p-4">
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <h3 id={title} tabIndex={-1} className="m-0 break-words text-lg font-bold text-encre outline-none">
          {pack.name}
        </h3>
        <p className="m-0 flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-encre-douce">
          <span className="font-bold tabular-nums text-prune">{euros(pack.price_cents)}</span>
          {pack.deposit_cents > 0 && <span className="tabular-nums">· acompte {euros(pack.deposit_cents)}</span>}
          {pack.economie_cents > 0 && (
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-prune">Économie de {euros(pack.economie_cents)}</span>
          )}
        </p>
      </div>
      {composition && <p className="m-0 text-sm text-encre-douce">{composition}</p>}

      <div className="flex flex-col gap-2 border-t border-encre/10 pt-3">
        <p className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">
          {selections(pack.sales)} · <span className="tabular-nums">{euros(pack.revenue_cents)}</span>
        </p>
        {pack.selections.length > 0 && (
          <ul aria-label={`Sélections du pack ${pack.name}`} className="m-0 flex list-none flex-wrap gap-2 p-0">
            {pack.selections.map((s) => (
              <li key={s.id} className="inline-flex max-w-full items-center gap-1 rounded-full bg-white pl-3 text-sm text-encre ring-1 ring-inset ring-encre/10">
                <span className="min-w-0 break-words">{s.name}</span>
                <button
                  id={`pack-${pack.id}-retirer-${s.id}`}
                  type="button"
                  aria-label={`Retirer la sélection de ${s.name}`}
                  aria-disabled={busy}
                  onClick={() => setConfirmed(s.id)}
                  className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full text-texte-discret hover:bg-tuile-rose hover:text-alerte ${focus}`}
                >
                  <span aria-hidden="true">×</span>
                </button>
              </li>
            ))}
          </ul>
        )}
        {page.participants.length > 0 && (
          <form onSubmit={add} className="flex flex-wrap items-end gap-2">
            <label className={`${labelClass} w-full sm:w-auto sm:max-w-xs sm:flex-1`}>
              Participant
              <select value={participant} onChange={(e) => setParticipant(e.target.value)} className={fieldClass}>
                <option value="">Choisir un participant…</option>
                {page.participants.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.name}
                  </option>
                ))}
              </select>
            </label>
            <button type="submit" aria-disabled={busy || !participant} className={secondaryClass}>
              Ajouter au participant
            </button>
          </form>
        )}
      </div>

      {confirmed !== null && (
        <div className="flex flex-wrap items-center gap-3 rounded-lg bg-tuile-rose p-3">
          <p id={question} tabIndex={-1} className="m-0 min-w-0 text-sm font-semibold text-alerte outline-none">
            {confirmed === "pack" ? "Supprimer ce pack d'inscription ?" : "Retirer ce pack de ce participant ?"}
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={busy}
              onClick={() =>
                confirmed === "pack"
                  ? act({ gesture: "pack_supprimer", id: pack.id }, DELETED, "packs", "prix-packs", () => setConfirmed(null))
                  : act({ gesture: "selection_retirer", id: pack.id, selection: confirmed }, SELECTION_REMOVED, key, title, () => setConfirmed(null))
              }
              className={danger}
            >
              {confirmed === "pack" ? "Supprimer" : "Retirer"}
            </button>
            <button type="button" onClick={cancelConfirmation} className={`${buttonClass} text-encre-douce hover:bg-survol-liste`}>
              Annuler
            </button>
          </div>
        </div>
      )}

      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <button id={toggle} type="button" aria-expanded={editing} aria-controls={`${ids}-edition`} onClick={() => setEditing((o) => !o)} className={secondaryClass}>
          Modifier le pack
        </button>
        {confirmed !== "pack" && (
          <button id={remove} type="button" aria-disabled={busy} onClick={() => setConfirmed("pack")} className={subtleClass}>
            Supprimer
          </button>
        )}
        <Done message={echos.ok} />
      </div>
      <Refusal message={echos.refusal} />
      {editing && (
        <div id={`${ids}-edition`}>
          <FormPack
            page={page}
            pack={pack}
            busy={busy}
            buttonLabel="Enregistrer"
            refusal={null}
            onSend={(fields) => act({ gesture: "pack_modifier", id: pack.id, fields: fields }, HAS_DAY, key, toggle, () => setEditing(false))}
            onCancel={() => {
              setEditing(false);
              focusOn(toggle);
            }}
          />
        </div>
      )}
    </li>
  );
}
