import { useEffect, useRef, useState, type ReactNode } from "react";
import { useRegistreVat, type BaseRegistreVat, type RegistreVat } from "../api/academyContact";
import { vatError, normalizeVat } from "../lib/vatNumber";

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const entryClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-base sm:text-[15px] aria-[invalid=true]:border-alerte ${focus}`;

// ── Le n° de TVA et le registre (v1 `vat_number` + `vat_lookup`) ──────────────
//
// Partagé par la fiche contact de l'Academy et de Contacts, et par la fiche
// client d'une facture d'Administratif.
//
// Pendant la frappe, le numéro se contrôle (forme, clé belge). Valable, il part
// au registre après 400 ms : VIES rend le nom et l'adresse du siège, Recommand
// dit si l'entreprise est sur Peppol. Seuls les champs ENCORE VIDES se
// remplissent ; si le registre dit autre chose, un bouton propose de le
// reprendre. À l'ouverture d'une fiche qui a déjà un numéro, rien ne se
// remplit : on dit seulement ce que le registre sait.

type PairKey = "organisation_name" | "street" | "postal_code" | "city" | "country";
type Pair = { cle: PairKey; valeur: string };

// Ce que le registre remplit, et le numéro lui-même : tout formulaire qui porte ces six champs.
export type RegistreFields = Record<PairKey | "vat_number", string>;

function registrePairs(r: RegistreVat, person: boolean): Pair[] {
  const pairs: Pair[] = [
    { cle: "street", valeur: r.street ?? "" },
    { cle: "postal_code", valeur: r.postal_code ?? "" },
    { cle: "city", valeur: r.city ?? "" },
    { cle: "country", valeur: r.country ?? "" },
  ];
  // Le nom d'entreprise ne va qu'à une organisation.
  if (!person) pairs.unshift({ cle: "organisation_name", valeur: r.name ?? "" });
  return pairs.filter((p) => p.valeur);
}

const flatten = (s: string) => s.toLowerCase().replace(/[^a-z0-9]/g, "");

export function VatField({
  v,
  set,
  erreurs: errors,
  personne: person,
  base,
  libelle: label = "N° de TVA",
  help: help = "Pour une organisation assujettie : BE0790.631.657, ou le numéro d'un autre pays (FR, NL…). Il alimente le listing clients annuel.",
  classeField,
  onEntry,
}: {
  v: RegistreFields;
  set: (key: PairKey | "vat_number", value: string) => void;
  erreurs: Record<string, string[]>;
  personne: boolean;
  base: BaseRegistreVat;
  libelle?: string;
  help?: string;
  // La classe du champ de saisie : celle des autres champs de l'écran hôte.
  classeField?: string;
  // Entrée dans le champ : l'écran hôte enregistre (sinon rien).
  onEntry?: () => void;
}) {
  const number = normalizeVat(v.vat_number);
  const formatMistake = number ? vatError(number) : null;
  const valid = number && !formatMistake ? number : null;
  // Une faute de forme ne se dit pas au milieu de la frappe : au départ du
  // champ, ou dès que les 10 chiffres d'un numéro belge sont là. Une fiche
  // ouverte avec un numéro le dit tout de suite.
  const [left, setLeft] = useState(() => v.vat_number.trim() !== "");
  const figures = v.vat_number.toUpperCase().replace(/[^A-Z0-9]/g, "").replace(/^BE/, "").replace(/\D/g, "").length;
  const fullBelgian = number?.startsWith("BE") === true && figures >= 10;
  const localError = formatMistake && (left || fullBelgian) ? formatMistake : null;
  const [search, setSearch] = useState<string | null>(valid);
  // La frappe seule remplit : la fiche ouverte avec un numéro ne bouge pas.
  const entered = useRef(false);
  // Le numéro dont les champs vides ont été remplis, et combien. Tant que le
  // remplissage d'une réponse n'est pas décidé, l'état du registre attend :
  // le role=status change une seule fois, avec « champs vides remplis ».
  const [isFilled, setFilled] = useState<{ numero: string; n: number } | null>(null);
  const [resumed, setResumed] = useState(false);
  const vatField = useRef<HTMLInputElement>(null);
  const registre = useRegistreVat(search, base);

  useEffect(() => {
    if (valid === search) return;
    if (!valid) {
      setSearch(null);
      return;
    }
    const t = setTimeout(() => setSearch(valid), 400);
    return () => clearTimeout(t);
  }, [valid, search]);

  const r = registre.data && registre.data.vat_number === search ? registre.data : undefined;
  const pairs = r?.found ? registrePairs(r, person) : [];

  const fill = (overwrite: boolean) => {
    let n = 0;
    for (const p of pairs) {
      const current = v[p.cle];
      if (!overwrite && current.trim() !== "") continue;
      if (current === p.valeur) continue;
      set(p.cle, p.valeur);
      n += 1;
    }
    return n;
  };

  const pending = r?.found === true && entered.current && isFilled?.numero !== r.vat_number;
  const filled = r?.found === true && isFilled?.numero === r.vat_number && isFilled.n > 0;

  useEffect(() => {
    if (!pending || !r) return;
    setFilled({ numero: r.vat_number, n: fill(false) });
    // `remplir` lit les champs du rendu où le registre a répondu.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [r, pending]);

  const deferred = !pending && pairs.some((p) => v[p.cle].trim() !== "" && flatten(v[p.cle]) !== flatten(p.valeur));

  const mistakes = errors.vat_number ?? [];
  const described = ["aide-vat_number", "controle-vat_number", mistakes.length > 0 && "erreur-vat_number"].filter(Boolean).join(" ");

  let state: ReactNode = null;
  if (search && (registre.isFetching || pending || (!r && !registre.isError))) state = <span className="text-texte-discret">Recherche dans le registre TVA européen…</span>;
  else if (r?.found === true)
    state = (
      <>
        <span className="text-encre">Registre TVA : {r.name || r.vat_number}</span>
        {resumed ? (
          <span className="text-texte-discret"> · Données du registre reprises.</span>
        ) : (
          filled && <span className="text-texte-discret"> · champs vides remplis</span>
        )}
      </>
    );
  else if (r?.found === false) state = <span className="text-alerte">Ce numéro n'existe pas dans le registre TVA européen (VIES).</span>;
  else if (r || (search && registre.isError)) state = <span className="text-texte-discret">Registre TVA injoignable pour l'instant : remplis l'adresse à la main.</span>;

  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor="contact-vat_number" className="text-sm font-bold text-encre">
        {label}
      </label>
      <input
        id="contact-vat_number"
        ref={vatField}
        type="text"
        value={v.vat_number}
        onChange={(e) => {
          entered.current = true;
          setFilled((before) => (before ? { ...before, n: 0 } : before));
          setResumed(false);
          set("vat_number", e.target.value);
        }}
        onBlur={() => {
          setLeft(true);
          if (valid && v.vat_number !== valid) set("vat_number", valid);
        }}
        autoComplete="off"
        placeholder="BE0790.631.657"
        aria-invalid={mistakes.length > 0 || localError ? true : undefined}
        aria-describedby={described}
        onKeyDown={onEntry ? (e) => {
          if (e.key === "Enter") {
            e.preventDefault();
            onEntry();
          }
        } : undefined}
        className={classeField ?? entryClass}
      />
      <p id="aide-vat_number" className="m-0 text-xs text-texte-discret">
        {help}
      </p>
      <p id="controle-vat_number" className={`m-0 text-sm ${localError ? "font-bold text-alerte" : "text-ton-succes"}`}>
        {localError ?? (valid ? `Numéro valable : ${valid}` : "")}
      </p>
      {mistakes.length > 0 && (
        <p id="erreur-vat_number" className="m-0 text-sm font-bold text-alerte">
          {mistakes.join(" ")}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm">
        <p role="status" className="m-0" data-testid="registre-tva">
          {state}
          {/* Un séparateur que le lecteur d'écran entend entre l'état et le badge. */}
          {r?.peppol === true && !pending && (
            <>
              <span className="sr-only"> · </span>
              <span className="ml-2 inline-flex items-center rounded-full bg-tuile-pousse px-2 py-0.5 font-semibold text-ton-succes">
                Sur Peppol{r.peppol_address ? ` (${r.peppol_address})` : ""}
              </span>
            </>
          )}
          {r?.peppol === false && (
            <>
              <span className="sr-only"> · </span>
              <span className="ml-2 inline-flex items-center rounded-full bg-tuile-lavande px-2 py-0.5 font-semibold text-encre-douce">Pas sur Peppol</span>
            </>
          )}
        </p>
        {deferred && (
          <button
            type="button"
            onClick={() => {
              fill(true);
              setFilled((before) => (before ? { ...before, n: 0 } : before));
              setResumed(true);
              // Le bouton disparaît une fois les champs repris : le focus
              // revient au n° de TVA au lieu de tomber sur la page.
              vatField.current?.focus();
            }}
            className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}
          >
            Reprendre les données du registre
          </button>
        )}
      </div>
    </div>
  );
}
