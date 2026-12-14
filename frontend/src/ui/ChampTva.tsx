import { useEffect, useRef, useState, type ReactNode } from "react";
import { useRegistreTva, type BaseRegistreTva, type RegistreTva } from "../api/academyContact";
import { erreurTva, normaliserTva } from "../lib/numeroTva";

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const entree = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-base sm:text-[15px] aria-[invalid=true]:border-alerte ${focus}`;

// ── Le n° de TVA et le registre (v1 `numero_tva` + `vat_lookup`) ──────────────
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

type ClePaire = "organisation_name" | "street" | "postal_code" | "city" | "country";
type Paire = { cle: ClePaire; valeur: string };

// Ce que le registre remplit, et le numéro lui-même : tout formulaire qui porte ces six champs.
export type ChampsRegistre = Record<ClePaire | "vat_number", string>;

function pairesDuRegistre(r: RegistreTva, personne: boolean): Paire[] {
  const paires: Paire[] = [
    { cle: "street", valeur: r.street ?? "" },
    { cle: "postal_code", valeur: r.postal_code ?? "" },
    { cle: "city", valeur: r.city ?? "" },
    { cle: "country", valeur: r.country ?? "" },
  ];
  // Le nom d'entreprise ne va qu'à une organisation.
  if (!personne) paires.unshift({ cle: "organisation_name", valeur: r.name ?? "" });
  return paires.filter((p) => p.valeur);
}

const aplatir = (s: string) => s.toLowerCase().replace(/[^a-z0-9]/g, "");

export function ChampTva({
  v,
  poser,
  erreurs,
  personne,
  base,
  libelle = "N° de TVA",
  aide = "Pour une organisation assujettie : BE0790.631.657, ou le numéro d'un autre pays (FR, NL…). Il alimente le listing clients annuel.",
  classeChamp,
  onEntree,
}: {
  v: ChampsRegistre;
  poser: (cle: ClePaire | "vat_number", valeur: string) => void;
  erreurs: Record<string, string[]>;
  personne: boolean;
  base: BaseRegistreTva;
  libelle?: string;
  aide?: string;
  // La classe du champ de saisie : celle des autres champs de l'écran hôte.
  classeChamp?: string;
  // Entrée dans le champ : l'écran hôte enregistre (sinon rien).
  onEntree?: () => void;
}) {
  const numero = normaliserTva(v.vat_number);
  const fauteFormat = numero ? erreurTva(numero) : null;
  const valable = numero && !fauteFormat ? numero : null;
  // Une faute de forme ne se dit pas au milieu de la frappe : au départ du
  // champ, ou dès que les 10 chiffres d'un numéro belge sont là. Une fiche
  // ouverte avec un numéro le dit tout de suite.
  const [quitte, setQuitte] = useState(() => v.vat_number.trim() !== "");
  const chiffres = v.vat_number.toUpperCase().replace(/[^A-Z0-9]/g, "").replace(/^BE/, "").replace(/\D/g, "").length;
  const belgeComplet = numero?.startsWith("BE") === true && chiffres >= 10;
  const erreurLocale = fauteFormat && (quitte || belgeComplet) ? fauteFormat : null;
  const [recherche, setRecherche] = useState<string | null>(valable);
  // La frappe seule remplit : la fiche ouverte avec un numéro ne bouge pas.
  const saisi = useRef(false);
  // Le numéro dont les champs vides ont été remplis, et combien. Tant que le
  // remplissage d'une réponse n'est pas décidé, l'état du registre attend :
  // le role=status change une seule fois, avec « champs vides remplis ».
  const [rempli, setRempli] = useState<{ numero: string; n: number } | null>(null);
  const [repris, setRepris] = useState(false);
  const champTva = useRef<HTMLInputElement>(null);
  const registre = useRegistreTva(recherche, base);

  useEffect(() => {
    if (valable === recherche) return;
    if (!valable) {
      setRecherche(null);
      return;
    }
    const t = setTimeout(() => setRecherche(valable), 400);
    return () => clearTimeout(t);
  }, [valable, recherche]);

  const r = registre.data && registre.data.vat_number === recherche ? registre.data : undefined;
  const paires = r?.found ? pairesDuRegistre(r, personne) : [];

  const remplir = (ecraser: boolean) => {
    let n = 0;
    for (const p of paires) {
      const actuel = v[p.cle];
      if (!ecraser && actuel.trim() !== "") continue;
      if (actuel === p.valeur) continue;
      poser(p.cle, p.valeur);
      n += 1;
    }
    return n;
  };

  const enAttente = r?.found === true && saisi.current && rempli?.numero !== r.vat_number;
  const remplis = r?.found === true && rempli?.numero === r.vat_number && rempli.n > 0;

  useEffect(() => {
    if (!enAttente || !r) return;
    setRempli({ numero: r.vat_number, n: remplir(false) });
    // `remplir` lit les champs du rendu où le registre a répondu.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [r, enAttente]);

  const differe = !enAttente && paires.some((p) => v[p.cle].trim() !== "" && aplatir(v[p.cle]) !== aplatir(p.valeur));

  const fautes = erreurs.vat_number ?? [];
  const decrit = ["aide-vat_number", "controle-vat_number", fautes.length > 0 && "erreur-vat_number"].filter(Boolean).join(" ");

  let etat: ReactNode = null;
  if (recherche && (registre.isFetching || enAttente || (!r && !registre.isError))) etat = <span className="text-texte-discret">Recherche dans le registre TVA européen…</span>;
  else if (r?.found === true)
    etat = (
      <>
        <span className="text-encre">Registre TVA : {r.name || r.vat_number}</span>
        {repris ? (
          <span className="text-texte-discret"> · Données du registre reprises.</span>
        ) : (
          remplis && <span className="text-texte-discret"> · champs vides remplis</span>
        )}
      </>
    );
  else if (r?.found === false) etat = <span className="text-alerte">Ce numéro n'existe pas dans le registre TVA européen (VIES).</span>;
  else if (r || (recherche && registre.isError)) etat = <span className="text-texte-discret">Registre TVA injoignable pour l'instant : remplis l'adresse à la main.</span>;

  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor="contact-vat_number" className="text-sm font-bold text-encre">
        {libelle}
      </label>
      <input
        id="contact-vat_number"
        ref={champTva}
        type="text"
        value={v.vat_number}
        onChange={(e) => {
          saisi.current = true;
          setRempli((avant) => (avant ? { ...avant, n: 0 } : avant));
          setRepris(false);
          poser("vat_number", e.target.value);
        }}
        onBlur={() => {
          setQuitte(true);
          if (valable && v.vat_number !== valable) poser("vat_number", valable);
        }}
        autoComplete="off"
        placeholder="BE0790.631.657"
        aria-invalid={fautes.length > 0 || erreurLocale ? true : undefined}
        aria-describedby={decrit}
        onKeyDown={onEntree ? (e) => {
          if (e.key === "Enter") {
            e.preventDefault();
            onEntree();
          }
        } : undefined}
        className={classeChamp ?? entree}
      />
      <p id="aide-vat_number" className="m-0 text-xs text-texte-discret">
        {aide}
      </p>
      <p id="controle-vat_number" className={`m-0 text-sm ${erreurLocale ? "font-bold text-alerte" : "text-ton-succes"}`}>
        {erreurLocale ?? (valable ? `Numéro valable : ${valable}` : "")}
      </p>
      {fautes.length > 0 && (
        <p id="erreur-vat_number" className="m-0 text-sm font-bold text-alerte">
          {fautes.join(" ")}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm">
        <p role="status" className="m-0" data-testid="registre-tva">
          {etat}
          {/* Un séparateur que le lecteur d'écran entend entre l'état et le badge. */}
          {r?.peppol === true && !enAttente && (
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
        {differe && (
          <button
            type="button"
            onClick={() => {
              remplir(true);
              setRempli((avant) => (avant ? { ...avant, n: 0 } : avant));
              setRepris(true);
              // Le bouton disparaît une fois les champs repris : le focus
              // revient au n° de TVA au lieu de tomber sur la page.
              champTva.current?.focus();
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
