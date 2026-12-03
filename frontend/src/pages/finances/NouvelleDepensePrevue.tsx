import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useCreatePlannedExpense, usePlannedExpenseForm, type PlannedExpenseForm } from "../../api/finances";
import { lireMontantPositif, versSaisie } from "../../lib/montantSaisi";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton, focus } from "../academy/CadreAcademy";
import { CadreFinances, useLentilleFinances } from "./CadreFinances";

// « Signaler une dépense prévue » (v1 `financio/planned_expenses/new`,
// ISC-1546) : la seule écriture de la lentille. Le montant se saisit TVA
// comprise et se relit avec `lireMontantPositif`, le jumeau du `MontantSaisi`
// du serveur ; pôle, structure et catégorie se cherchent. Envoyée, la dépense
// entre dans la projection : retour à la Trésorerie de sa structure, qui le dit.

type Champ = "name" | "amount" | "date";
const ORDRE: Champ[] = ["name", "amount", "date"];
const champ = `min-h-11 w-full rounded-xl border bg-white px-3 text-[15px] text-loam-900 ${focus}`;
const etiquette = "block text-sm font-semibold text-loam-900";

export function NouvelleDepensePrevue() {
  const lentille = useLentilleFinances();
  const [params] = useSearchParams();
  const requete = usePlannedExpenseForm(params.get("structure_id"), lentille === true);
  return (
    <CadreFinances titre="Signaler une dépense prévue" lentille={lentille} requete={requete} memeVide>
      {(page) => <Formulaire key={page.frame.structure_id} page={page} />}
    </CadreFinances>
  );
}

function Formulaire({ page }: { page: PlannedExpenseForm }) {
  const id = useId();
  const navigate = useNavigate();
  const creer = useCreatePlannedExpense();
  const L = page.labels;
  const [v, setV] = useState({ name: "", amount: "", date: "", pole_id: "", structure_id: page.default_structure_id ?? "", category: "" });
  const [erreurs, setErreurs] = useState<Partial<Record<Champ, string>>>({});
  const [general, setGeneral] = useState<string | null>(null);
  const [refus, setRefus] = useState(0);
  const champs = useRef<Partial<Record<Champ, HTMLInputElement | null>>>({});
  const resume = useRef<HTMLParagraphElement>(null);
  // Chaque refus : le focus va au premier champ en faute, sinon au message.
  useEffect(() => {
    if (!refus) return;
    const premier = ORDRE.find((c) => erreurs[c] && champs.current[c]?.isConnected);
    (premier ? champs.current[premier] : resume.current)?.focus();
  }, [refus]); // eslint-disable-line react-hooks/exhaustive-deps

  const refuser = (parChamp: Partial<Record<Champ, string>>, autre: string | null) => {
    setErreurs(parChamp);
    setGeneral(autre);
    setRefus((n) => n + 1);
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    const manque: Partial<Record<Champ, string>> = {};
    if (!v.name.trim()) manque.name = "Dis ce que c'est.";
    const cents = lireMontantPositif(v.amount);
    if (cents === null) manque.amount = v.amount.trim() ? "Ce montant ne se lit pas : écris par exemple 1 200 ou 1 200,50." : "Indique le montant estimé.";
    if (!v.date) manque.date = "Choisis la date prévue.";
    else if (v.date < page.min_date) manque.date = "Une dépense prévue est pour aujourd'hui ou plus tard.";
    if (Object.keys(manque).length) return refuser(manque, null);
    creer.mutate(
      {
        name: v.name.trim(),
        amount_excl_vat_euros: versSaisie(cents as number),
        payment_date: v.date,
        structure_id: v.structure_id,
        pole_id: v.pole_id,
        category: v.category,
      },
      {
        onSuccess: (expense) =>
          void navigate(`/finances/treasury?${new URLSearchParams({ structure_id: String(expense.structure_id) })}`, { state: { annonce: page.created } }),
        onError: (err) => {
          const messages = err instanceof ApiError ? (err.details as { error?: { messages?: string[] } }).error?.messages : undefined;
          refuser({}, messages?.length ? messages.join(" ") : "La dépense n'a pas pu être signalée. Réessaie dans un instant.");
        },
      },
    );
  };

  // Écrire dans un champ en faute retire son message.
  const change = (c: "name" | "amount" | "date", valeur: string) => {
    setV({ ...v, [c]: valeur });
    if (erreurs[c]) setErreurs({ ...erreurs, [c]: undefined });
  };

  const proprietes = (c: Champ, aide?: string) => ({
    id: `${id}-${c}`,
    ref: (el: HTMLInputElement | null) => {
      champs.current[c] = el;
    },
    "aria-invalid": erreurs[c] ? true : undefined,
    "aria-describedby": [erreurs[c] ? `${id}-${c}-erreur` : null, aide].filter(Boolean).join(" ") || undefined,
    className: `${champ} ${erreurs[c] ? "border-danger-700" : "border-loam-200"}`,
  });
  const message = (c: Champ) =>
    erreurs[c] ? (
      <span key={refus} id={`${id}-${c}-erreur`} role="alert" className="block text-sm text-danger-700">
        {erreurs[c]}
      </span>
    ) : null;

  const poles = [{ valeur: "", libelle: L.no_pole }, ...page.poles.map((p) => ({ valeur: p.id, libelle: p.label }))];
  const structures = page.structures.map((s) => ({ valeur: s.id, libelle: s.name }));
  const categories = [{ valeur: "", libelle: L.no_category }, ...page.categories.map((c) => ({ valeur: c, libelle: c }))];
  const retour = `/finances/treasury?${new URLSearchParams({ structure_id: page.frame.structure_id })}`;

  return (
    <form
      noValidate
      onSubmit={envoyer}
      className="flex max-w-xl flex-col gap-5 rounded-2xl border border-loam-200/70 bg-white p-5 sm:p-6"
      data-testid="finances-planned-form"
    >
      {general && (
        <p key={refus} ref={resume} role="alert" tabIndex={-1} className="m-0 rounded-lg bg-danger-50 px-3 py-2 text-sm text-danger-700 focus:outline-none">
          {general}
        </p>
      )}
      <div className="flex flex-col gap-1.5">
        <label htmlFor={`${id}-name`} className={etiquette}>
          {L.name}
        </label>
        <input type="text" value={v.name} placeholder={L.name_placeholder} onChange={(e) => change("name", e.target.value)} {...proprietes("name")} />
        {message("name")}
      </div>
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
        <div className="flex min-w-0 flex-col gap-1.5">
          <label htmlFor={`${id}-amount`} className={etiquette}>
            {L.amount}
          </label>
          <input
            type="text"
            inputMode="decimal"
            autoComplete="off"
            value={v.amount}
            onChange={(e) => change("amount", e.target.value)}
            {...proprietes("amount", `${id}-amount-aide`)}
          />
          <span id={`${id}-amount-aide`} className="text-xs text-loam-600">
            {L.amount_hint}
          </span>
          {message("amount")}
        </div>
        <div className="flex min-w-0 flex-col gap-1.5">
          <label htmlFor={`${id}-date`} className={etiquette}>
            {L.date}
          </label>
          <input type="date" min={page.min_date} value={v.date} onChange={(e) => change("date", e.target.value)} {...proprietes("date")} />
          {message("date")}
        </div>
      </div>
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
        <div className="flex min-w-0 flex-col gap-1.5">
          <ListeCherchable
            etiquette={L.pole}
            etiquetteVisible={etiquette}
            options={poles}
            valeur={v.pole_id}
            onChoisir={(pole_id) => setV({ ...v, pole_id })}
            testId="finances-planned-pole"
          />
        </div>
        {structures.length > 1 && (
          <div className="flex min-w-0 flex-col gap-1.5">
            <ListeCherchable
              etiquette={L.structure}
              etiquetteVisible={etiquette}
              options={structures}
              valeur={v.structure_id}
              onChoisir={(structure_id) => setV({ ...v, structure_id })}
              testId="finances-planned-structure"
            />
          </div>
        )}
      </div>
      <div className="flex min-w-0 flex-col gap-1.5">
        <ListeCherchable
          etiquette={L.category}
          etiquetteVisible={etiquette}
          options={categories}
          valeur={v.category}
          onChoisir={(category) => setV({ ...v, category })}
          testId="finances-planned-category"
        />
      </div>
      <p className="m-0 text-sm leading-relaxed text-loam-600">{L.explain}</p>
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={creer.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {creer.isPending ? "En cours…" : L.submit}
        </button>
        <Link to={retour} className={`${bouton} text-loam-700 hover:text-loam-900`}>
          {L.cancel}
        </Link>
      </div>
    </form>
  );
}
