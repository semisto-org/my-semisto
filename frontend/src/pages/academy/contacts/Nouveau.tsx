import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../../api/client";
import { useCreerContact, useFormulaireContact, type FormulaireContact, type NouveauContact } from "../../../api/academyContact";
import { texteEnHtml } from "../../../api/projectMessage";
import { bouton, carte, focus, useLentille } from "../annuaire/Cadre";
import { AccesReserve, ACCENT, Ariane, OngletsAcademy } from "./Commun";

// « Nouveau contact » et « Ajouter un·e formateur·rice », d'après l'écran v1
// `/academio/contacts/new` (`contacts/_form`) : les mêmes champs, l'étiquette
// « academy » posée d'office (et « formateur·rice » depuis les Formateur·rices),
// la recherche restée sans résultat reprise dans le champ qui lui correspond.
// Pas encore ici : la recherche du n° de TVA dans VIES (le n° est contrôlé à
// l'enregistrement) ; les organisations liées se posent en v1 (« Modifier »).

type Champs = Required<Omit<NouveauContact, "notes">> & { notes: string };

const VIDE: Champs = {
  kind: "person",
  organisation_name: "",
  first_name: "",
  last_name: "",
  email: "",
  phone: "",
  tag_list: "",
  vat_number: "",
  street: "",
  postal_code: "",
  city: "",
  country: "",
  linkedin_url: "",
  region: "",
  internship_invited: false,
  send_internship_invitation: false,
  notes: "",
};

// L'ordre des champs à l'écran : la première erreur dans cet ordre prend le focus.
const ORDRE: (keyof Champs)[] = [
  "kind",
  "organisation_name",
  "first_name",
  "last_name",
  "email",
  "phone",
  "vat_number",
  "street",
  "postal_code",
  "city",
  "country",
  "linkedin_url",
  "region",
  "internship_invited",
  "send_internship_invitation",
  "tag_list",
  "notes",
];

// Les champs qu'un seul type de contact affiche.
const CHAMPS_ORGANISATION = ["organisation_name"];
const CHAMPS_PERSONNE = ["first_name", "last_name", "linkedin_url", "region", "internship_invited", "send_internship_invitation"];

export function Nouveau() {
  const lentille = useLentille();
  const [params] = useSearchParams();
  const requete = useFormulaireContact(params, lentille === true);
  const refuse = lentille === false || (requete.error instanceof ApiError && requete.error.status === 403);
  const d = requete.data;
  const formateur = params.get("role") === "facilitator";
  const titre = d?.titre ?? (formateur ? "Ajouter un·e formateur·rice" : "Nouveau contact");
  const retour = d?.retour ?? (formateur ? { libelle: "Formateur·rices", url: "/app/academy/annuaire/formateurs" } : { libelle: "Réseau Academy", url: "/app/academy/annuaire/reseau" });

  return (
    <div className="flex min-w-0 max-w-[1080px] flex-col gap-6">
      <Ariane etapes={[retour]} courant={titre} />
      {refuse ? (
        <AccesReserve />
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement du formulaire…
        </p>
      ) : requete.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void requete.refetch()} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <>
          <OngletsAcademy onglets={d.onglets} />
          <div>
            <h1 className="m-0 text-[clamp(1.8rem,6vw,2.6rem)] font-black leading-tight" style={{ color: ACCENT }}>
              {d.titre}
            </h1>
            <p className="m-0 mt-1.5 max-w-xl text-sm text-loam-700">{d.aide}</p>
          </div>
          <Formulaire d={d} />
        </>
      ) : null}
    </div>
  );
}

function Formulaire({ d }: { d: FormulaireContact }) {
  const [v, setV] = useState<Champs>({ ...VIDE, ...d.valeurs });
  const [erreurs, setErreurs] = useState<Record<string, string[]>>({});
  const [general, setGeneral] = useState<string[]>([]);
  const [aFocaliser, setAFocaliser] = useState(false);
  const creer = useCreerContact();
  const navigate = useNavigate();
  const resume = useRef<HTMLDivElement>(null);
  const personne = v.kind === "person";

  const poser = <K extends keyof Champs>(cle: K, valeur: Champs[K]) => setV((avant) => ({ ...avant, [cle]: valeur }));

  // Après un refus : le focus va au premier champ fautif, sinon au résumé.
  useEffect(() => {
    if (!aFocaliser) return;
    setAFocaliser(false);
    const cle = ORDRE.find((c) => erreurs[c]?.length);
    const champ = cle && document.getElementById(`contact-${cle}`);
    (champ instanceof HTMLElement ? champ : resume.current)?.focus();
  }, [aFocaliser, erreurs]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    setErreurs({});
    setGeneral([]);
    const corps: NouveauContact = { ...v, notes: v.notes.trim() ? texteEnHtml(v.notes) : "" };
    // Les champs d'une personne ne partent pas pour une organisation, et inversement.
    if (personne) corps.organisation_name = "";
    else Object.assign(corps, { first_name: "", last_name: "", linkedin_url: "", region: "", internship_invited: false, send_internship_invitation: false });
    creer.mutate(corps, {
      onSuccess: (r) => navigate(r.contact.url.replace(/^\/app/, ""), { state: { message: r.message } }),
      onError: (err) => {
        const details = err instanceof ApiError ? (err.details as { error?: { messages?: string[]; champs?: Record<string, string[]> } }).error : undefined;
        if (err instanceof ApiError && err.status === 422 && details) {
          const champs = details.champs ?? {};
          // Une erreur sur un champ absent de l'écran (celui de l'autre type de
          // contact, ou un champ sans case ici) se lit dans le résumé.
          const affiche = (c: string) => (ORDRE as string[]).includes(c) && !(personne ? CHAMPS_ORGANISATION : CHAMPS_PERSONNE).includes(c);
          const connus = Object.fromEntries(Object.entries(champs).filter(([c]) => affiche(c)));
          const autres = Object.entries(champs)
            .filter(([c]) => !affiche(c))
            .flatMap(([, m]) => m);
          setErreurs(connus);
          setGeneral(Object.keys(connus).length || autres.length ? autres : (details.messages ?? []));
        } else {
          setGeneral(["Le contact n'a pas pu être créé. Ce que tu as saisi est gardé."]);
        }
        setAFocaliser(true);
      },
    });
  };

  const nbErreurs = Object.values(erreurs).flat().length + general.length;

  return (
    <form onSubmit={envoyer} noValidate className={`${carte} flex max-w-2xl flex-col gap-4 p-5 sm:p-6`} aria-label={d.titre}>
      {nbErreurs > 0 && (
        <div ref={resume} tabIndex={-1} role="alert" className={`rounded-lg border border-red-200 bg-red-50 p-3 text-sm text-red-800 ${focus}`}>
          <p className="m-0 font-bold">Le contact n'est pas créé : corrige ce qui est indiqué.</p>
          {general.length > 0 && (
            <ul className="m-0 mt-1 pl-5">
              {general.map((m) => (
                <li key={m}>{m}</li>
              ))}
            </ul>
          )}
        </div>
      )}

      <Champ id="kind" libelle="Type de contact" erreurs={erreurs}>
        {(aria) => (
          <select id="contact-kind" value={v.kind} onChange={(e) => poser("kind", e.target.value as Champs["kind"])} className={entree} {...aria}>
            <option value="person">Personne</option>
            <option value="organisation">Organisation</option>
          </select>
        )}
      </Champ>

      {personne ? (
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <Texte id="first_name" libelle="Prénom" v={v} poser={poser} erreurs={erreurs} autoComplete="given-name" />
          <Texte id="last_name" libelle="Nom" v={v} poser={poser} erreurs={erreurs} autoComplete="family-name" />
        </div>
      ) : (
        <Texte id="organisation_name" libelle="Organisation" v={v} poser={poser} erreurs={erreurs} autoComplete="organization" />
      )}
      <Texte id="email" libelle="Email" type="email" v={v} poser={poser} erreurs={erreurs} autoComplete="email" />
      <Texte id="phone" libelle="Téléphone" type="tel" v={v} poser={poser} erreurs={erreurs} autoComplete="tel" />
      <Texte
        id="vat_number"
        libelle="N° de TVA"
        v={v}
        poser={poser}
        erreurs={erreurs}
        aide="Pour une organisation assujettie : BE0790.631.657, ou le numéro d'un autre pays (FR, NL…). Il alimente le listing clients annuel."
        autoComplete="off"
      />

      <fieldset className="m-0 flex min-w-0 flex-col gap-3 border-0 p-0">
        <legend className="mb-1 p-0 text-sm font-bold text-loam-800">Adresse de facturation</legend>
        <Texte id="street" libelle="Rue et numéro" v={v} poser={poser} erreurs={erreurs} autoComplete="street-address" />
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-[8rem_minmax(0,1fr)_6rem]">
          <Texte id="postal_code" libelle="Code postal" v={v} poser={poser} erreurs={erreurs} autoComplete="postal-code" />
          <Texte id="city" libelle="Localité" v={v} poser={poser} erreurs={erreurs} autoComplete="address-level2" />
          <Texte id="country" libelle="Pays" v={v} poser={poser} erreurs={erreurs} maxLength={2} placeholder="BE" autoComplete="country" />
        </div>
      </fieldset>

      {personne && (
        <>
          <Texte id="linkedin_url" libelle="Adresse du profil LinkedIn" type="url" v={v} poser={poser} erreurs={erreurs} placeholder="https://www.linkedin.com/in/…" />
          <Texte id="region" libelle="Région" v={v} poser={poser} erreurs={erreurs} />
          <Case
            id="internship_invited"
            libelle="Activer la possibilité de marquer son intérêt pour un stage"
            aide="La personne trouve une section « Stage » dans son profil My Semisto (connexion avec cette adresse e-mail) et peut s'y rendre disponible."
            v={v}
            poser={poser}
            erreurs={erreurs}
          />
          <Case
            id="send_internship_invitation"
            libelle="Envoyer l'e-mail d'invitation à la personne"
            aide="Seulement si la case ci-dessus est cochée. L'e-mail contient un bouton qui la connecte directement à son profil My Semisto. Cocher à nouveau plus tard renvoie l'e-mail."
            v={v}
            poser={poser}
            erreurs={erreurs}
          />
        </>
      )}

      <Texte id="tag_list" libelle="Étiquettes" v={v} poser={poser} erreurs={erreurs} aide="Étiquettes séparées par des virgules" list="etiquettes-du-hub" />
      <datalist id="etiquettes-du-hub">
        {d.etiquettes_du_hub.map((t) => (
          <option key={t} value={t} />
        ))}
      </datalist>

      <Champ id="notes" libelle="Notes" erreurs={erreurs} aide="Une ligne vide sépare les paragraphes.">
        {(aria) => <textarea id="contact-notes" rows={4} value={v.notes} onChange={(e) => poser("notes", e.target.value)} className={entree} {...aria} />}
      </Champ>

      <div>
        <button type="submit" aria-disabled={creer.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {creer.isPending ? "Création…" : "Créer le contact"}
        </button>
        <p role="status" className="sr-only">
          {creer.isPending ? "Création du contact…" : ""}
        </p>
      </div>
    </form>
  );
}

const entree = `min-h-11 w-full min-w-0 rounded-lg border border-loam-300 bg-white px-3 py-2 text-base sm:text-[15px] aria-[invalid=true]:border-red-600 ${focus}`;

type Aria = { "aria-invalid"?: true; "aria-describedby"?: string };

function Champ({ id, libelle, erreurs, aide, children }: { id: string; libelle: string; erreurs: Record<string, string[]>; aide?: string; children: (aria: Aria) => ReactNode }) {
  const fautes = erreurs[id] ?? [];
  const decrit = [aide && `aide-${id}`, fautes.length > 0 && `erreur-${id}`].filter(Boolean).join(" ");
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={`contact-${id}`} className="text-sm font-bold text-loam-800">
        {libelle}
      </label>
      {children({ "aria-invalid": fautes.length > 0 ? true : undefined, "aria-describedby": decrit || undefined })}
      {aide && (
        <p id={`aide-${id}`} className="m-0 text-xs text-loam-600">
          {aide}
        </p>
      )}
      {fautes.length > 0 && (
        <p id={`erreur-${id}`} className="m-0 text-sm font-bold text-red-700">
          {fautes.join(" ")}
        </p>
      )}
    </div>
  );
}

type PropsChamp = {
  id: Exclude<keyof Champs, "internship_invited" | "send_internship_invitation" | "kind">;
  libelle: string;
  v: Champs;
  poser: <K extends keyof Champs>(cle: K, valeur: Champs[K]) => void;
  erreurs: Record<string, string[]>;
  aide?: string;
  type?: string;
  autoComplete?: string;
  placeholder?: string;
  maxLength?: number;
  list?: string;
};

function Texte({ id, libelle, v, poser, erreurs, aide, type = "text", ...reste }: PropsChamp) {
  return (
    <Champ id={id} libelle={libelle} erreurs={erreurs} aide={aide}>
      {(aria) => <input id={`contact-${id}`} type={type} value={v[id]} onChange={(e) => poser(id, e.target.value)} className={entree} {...reste} {...aria} />}
    </Champ>
  );
}

function Case({
  id,
  libelle,
  aide,
  v,
  poser,
  erreurs,
}: {
  id: "internship_invited" | "send_internship_invitation";
  libelle: string;
  aide: string;
  v: Champs;
  poser: <K extends keyof Champs>(cle: K, valeur: Champs[K]) => void;
  erreurs: Record<string, string[]>;
}) {
  const fautes = erreurs[id] ?? [];
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={`contact-${id}`} className="flex min-h-11 cursor-pointer items-start gap-3 text-sm font-bold text-loam-800">
        <input
          id={`contact-${id}`}
          type="checkbox"
          checked={v[id]}
          onChange={(e) => poser(id, e.target.checked)}
          aria-describedby={[`aide-${id}`, fautes.length > 0 && `erreur-${id}`].filter(Boolean).join(" ")}
          aria-invalid={fautes.length > 0 ? true : undefined}
          className={`mt-0.5 h-5 w-5 flex-none ${focus}`}
        />
        <span>{libelle}</span>
      </label>
      <p id={`aide-${id}`} className="m-0 pl-8 text-xs text-loam-600">
        {aide}
      </p>
      {fautes.length > 0 && (
        <p id={`erreur-${id}`} className="m-0 pl-8 text-sm font-bold text-red-700">
          {fautes.join(" ")}
        </p>
      )}
    </div>
  );
}
