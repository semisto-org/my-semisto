import { useEffect, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../../api/client";
import {
  useCreerContact,
  useFormulaireContact,
  useModifierContact,
  useRegistreTva,
  type FormulaireContact,
  type NouveauContact,
  type RegistreTva,
} from "../../../api/academyContact";
import { useCreerContactCrm, useModifierContactCrm } from "../../../api/contacts";
import { erreurTva, normaliserTva } from "../../../lib/numeroTva";
import { texteEnHtml } from "../../../api/projectMessage";
import { EditeurRiche } from "../../messagerie/EditeurRiche";
import { envoyerFichier } from "../../../api/envoiDirect";
import { assainir } from "../../messagerie/riche";
import { notesEditables } from "../TypeFiche";
import { bouton, carte, focus, useLentille } from "../annuaire/Cadre";
import { AccesReserve, ACCENT, Ariane, OngletsAcademy } from "./Commun";

// « Nouveau contact » et « Ajouter un·e formateur·rice », d'après l'écran v1
// `/academio/contacts/new` (`contacts/_form`) : les mêmes champs, l'étiquette
// « academy » posée d'office (et « formateur·rice » depuis les Formateur·rices),
// la recherche restée sans résultat reprise dans le champ qui lui correspond.
// Le n° de TVA se contrôle pendant la frappe et, valable, va chercher le nom
// et l'adresse du siège dans VIES (et Peppol), comme en v1. Les organisations
// liées se posent à la modification.
//
// Le même formulaire sert « Modifier le contact » (`Modifier`, écran v1
// `/academio/contacts/:id/edit`) : tous les champs pré-remplis, les notes dans
// l'éditeur riche, et pour une personne ses organisations liées.

type Champs = Required<Omit<NouveauContact, "notes" | "organisation_ids" | "new_organisation_names">> & { notes: string };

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
const ORDRE: (keyof Champs | "new_organisation_names")[] = [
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
  "new_organisation_names",
  "notes",
];

// Les champs qu'un seul type de contact affiche.
const CHAMPS_ORGANISATION: (keyof NouveauContact)[] = ["organisation_name"];
const CHAMPS_PERSONNE: (keyof NouveauContact)[] = [
  "first_name",
  "last_name",
  "linkedin_url",
  "region",
  "internship_invited",
  "send_internship_invitation",
  "new_organisation_names",
];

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

// `lentille` : le formulaire écrit par l'API de l'Academy (par défaut) ou par
// celle de la lentille Contacts, où les notes s'écrivent dans l'éditeur riche
// dès la création.
export function Formulaire({ d, lentille = "academy" }: { d: FormulaireContact; lentille?: "academy" | "contacts" }) {
  const edition = d.contact_id !== undefined;
  const crm = lentille === "contacts";
  const notesRiches = edition || crm;
  const [v, setV] = useState<Champs>({ ...VIDE, ...d.valeurs });
  const notesHtml = useRef(d.notes_source_html ?? d.notes_html ?? "");
  const riches = useMemo(() => d.notes_editable ?? notesEditables(d.notes_html ?? ""), [d.notes_editable, d.notes_html]);
  const [liees, setLiees] = useState<number[]>(d.organisations_liees ?? []);
  const [nouvelles, setNouvelles] = useState("");
  const [filtre, setFiltre] = useState("");
  const [erreurs, setErreurs] = useState<Record<string, string[]>>({});
  const [general, setGeneral] = useState<string[]>([]);
  const [aFocaliser, setAFocaliser] = useState(false);
  const creerAcademy = useCreerContact();
  const modifierAcademy = useModifierContact(d.contact_id ?? 0);
  const creerCrm = useCreerContactCrm();
  const modifierCrm = useModifierContactCrm(d.contact_id ?? 0);
  const creer = crm ? creerCrm : creerAcademy;
  const modifier = crm ? modifierCrm : modifierAcademy;
  const enCours = edition ? modifier.isPending : creer.isPending;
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
    if (enCours) return;
    setErreurs({});
    setGeneral([]);
    const corps: NouveauContact = { ...v, notes: v.notes.trim() ? texteEnHtml(v.notes) : "" };
    if (notesRiches) {
      // Des notes que l'éditeur ne sait pas garder ne repartent pas.
      if (riches) corps.notes = notesHtml.current;
      else delete corps.notes;
    }
    if (edition && personne) Object.assign(corps, { organisation_ids: liees, new_organisation_names: nouvelles });
    // Les champs d'une personne ne partent pas pour une organisation, et
    // inversement : ils restent tels qu'en base, comme en v1 (l'écran ne les
    // montre pas, il ne les efface pas non plus).
    (personne ? CHAMPS_ORGANISATION : CHAMPS_PERSONNE).forEach((c) => delete corps[c]);
    (edition ? modifier : creer).mutate(corps, {
      onSuccess: (r) => navigate(r.contact.url.replace(/^\/app/, ""), { state: { message: r.message } }),
      onError: (err) => {
        const details = err instanceof ApiError ? (err.details as { error?: { messages?: string[]; champs?: Record<string, string[]> } }).error : undefined;
        if (err instanceof ApiError && err.status === 422 && details) {
          const champs = details.champs ?? {};
          // Une erreur sur un champ absent de l'écran (celui de l'autre type de
          // contact, ou un champ sans case ici) se lit dans le résumé.
          const affiche = (c: string) => (ORDRE as string[]).includes(c) && !(personne ? CHAMPS_ORGANISATION : CHAMPS_PERSONNE).includes(c as keyof NouveauContact);
          const connus = Object.fromEntries(Object.entries(champs).filter(([c]) => affiche(c)));
          const autres = Object.entries(champs)
            .filter(([c]) => !affiche(c))
            .flatMap(([, m]) => m);
          setErreurs(connus);
          setGeneral(Object.keys(connus).length || autres.length ? autres : (details.messages ?? []));
        } else {
          setGeneral([edition ? "Le contact n'a pas pu être enregistré. Ce que tu as saisi est gardé." : "Le contact n'a pas pu être créé. Ce que tu as saisi est gardé."]);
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
          <p className="m-0 font-bold">{edition ? "Le contact n'est pas enregistré" : "Le contact n'est pas créé"} : corrige ce qui est indiqué.</p>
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
      <ChampTva v={v} poser={poser} erreurs={erreurs} personne={personne} base={crm ? "/my/contacts" : "/my/academy/contacts"} />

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

      {edition && personne && d.organisations && (
        <Organisations
          organisations={d.organisations}
          liees={liees}
          setLiees={setLiees}
          filtre={filtre}
          setFiltre={setFiltre}
          nouvelles={nouvelles}
          setNouvelles={setNouvelles}
          erreurs={erreurs}
        />
      )}

      {notesRiches ? (
        <div className="flex min-w-0 flex-col gap-1">
          <span id="contact-notes-libelle" className="text-sm font-bold text-loam-800">
            Notes
          </span>
          {riches ? (
            <div className="rounded-lg border border-loam-300 bg-white">
              <EditeurRiche
                id="contact-notes"
                label="Notes"
                labelledBy="contact-notes-libelle"
                initial={d.notes_source_html ?? d.notes_html ?? ""}
                televerser={(f) => envoyerFichier(f, { hubId: null })}
                onChange={(html) => {
                  notesHtml.current = html;
                }}
              />
            </div>
          ) : (
            <>
              <div
                role="group"
                aria-labelledby="contact-notes-libelle"
                className="break-words rounded-lg border border-loam-900/10 bg-loam-50/60 px-3 py-2 text-[15px] text-loam-900"
                dangerouslySetInnerHTML={{ __html: assainir(d.notes_html ?? "") }}
              />
              <p className="m-0 text-xs text-loam-600">
                Ces notes portent une mise en forme ou un contenu que cet écran ne sait pas garder.{" "}
                <a href={d.edition_v1} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
                  Modifier les notes dans l'ancienne interface
                </a>
              </p>
            </>
          )}
        </div>
      ) : (
        <Champ id="notes" libelle="Notes" erreurs={erreurs} aide="Une ligne vide sépare les paragraphes.">
          {(aria) => <textarea id="contact-notes" rows={4} value={v.notes} onChange={(e) => poser("notes", e.target.value)} className={entree} {...aria} />}
        </Champ>
      )}

      <div>
        <button type="submit" aria-disabled={enCours || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {edition ? (enCours ? "Enregistrement…" : "Enregistrer") : enCours ? "Création…" : "Créer le contact"}
        </button>
        <p role="status" className="sr-only">
          {enCours ? (edition ? "Enregistrement du contact…" : "Création du contact…") : ""}
        </p>
      </div>
    </form>
  );
}

// Les organisations liées d'une personne (`contacts/_form`, à la modification) :
// des cases à cocher, filtrables quand elles sont nombreuses (les cochées
// restent visibles), et les noms des organisations à créer.
//
// « Les cochées » sont celles du moment où le filtre a changé, pas celles de
// l'instant : décocher une organisation qui ne correspond pas au filtre ne la
// fait pas disparaître sous le focus (qui tomberait sur le body). Elle s'en va
// au prochain changement du filtre.
function Organisations({
  organisations,
  liees,
  setLiees,
  filtre,
  setFiltre,
  nouvelles,
  setNouvelles,
  erreurs,
}: {
  organisations: { id: number; nom: string }[];
  liees: number[];
  setLiees: (ids: number[]) => void;
  filtre: string;
  setFiltre: (s: string) => void;
  nouvelles: string;
  setNouvelles: (s: string) => void;
  erreurs: Record<string, string[]>;
}) {
  const [gardees, setGardees] = useState<number[]>(liees);
  const q = filtre.trim().toLowerCase();
  const visibles = q ? organisations.filter((o) => o.nom.toLowerCase().includes(q) || gardees.includes(o.id)) : organisations;
  const fautes = [...(erreurs.organisation_ids ?? []), ...(erreurs.new_organisation_names ?? [])];
  return (
    <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0" aria-describedby="organisations-compte">
      <legend className="mb-1 p-0 text-sm font-bold text-loam-800">Organisations liées</legend>
      <p id="organisations-compte" className="m-0 text-xs text-loam-600" aria-live="polite">
        {liees.length === 0 ? "Aucune organisation liée." : liees.length === 1 ? "1 organisation liée." : `${liees.length} organisations liées.`}
      </p>
      {organisations.length > 8 && (
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor="contact-filtre-organisations" className="text-sm font-bold text-loam-800">
            Filtrer les organisations
          </label>
          <input
            id="contact-filtre-organisations"
            type="search"
            value={filtre}
            onChange={(e) => {
              setFiltre(e.target.value);
              setGardees(liees);
            }}
            className={entree}
          />
        </div>
      )}
      {organisations.length === 0 ? (
        <p className="m-0 text-sm text-loam-600">Aucune organisation dans le hub pour l'instant.</p>
      ) : visibles.length === 0 ? (
        <p className="m-0 text-sm text-loam-600">Aucune organisation ne correspond.</p>
      ) : (
        <ul className="m-0 grid max-h-72 list-none grid-cols-1 gap-x-4 overflow-y-auto p-0 sm:grid-cols-2">
          {visibles.map((o) => (
            <li key={o.id}>
              <label htmlFor={`organisation-${o.id}`} className="flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-loam-900">
                <input
                  id={`organisation-${o.id}`}
                  type="checkbox"
                  checked={liees.includes(o.id)}
                  onChange={(e) => setLiees(e.target.checked ? [...liees, o.id] : liees.filter((x) => x !== o.id))}
                  className={`h-5 w-5 flex-none ${focus}`}
                />
                <span className="min-w-0 [overflow-wrap:anywhere]">{o.nom}</span>
              </label>
            </li>
          ))}
        </ul>
      )}
      <div className="flex min-w-0 flex-col gap-1">
        <label htmlFor="contact-new_organisation_names" className="text-sm font-bold text-loam-800">
          Nouvelles organisations
        </label>
        <input
          id="contact-new_organisation_names"
          value={nouvelles}
          onChange={(e) => setNouvelles(e.target.value)}
          aria-describedby={["aide-new_organisation_names", fautes.length > 0 && "erreur-new_organisation_names"].filter(Boolean).join(" ")}
          aria-invalid={fautes.length > 0 ? true : undefined}
          className={entree}
        />
        <p id="aide-new_organisation_names" className="m-0 text-xs text-loam-600">
          Noms séparés par des virgules : chacune est créée dans le hub et liée à la personne.
        </p>
        {fautes.length > 0 && (
          <p id="erreur-new_organisation_names" className="m-0 text-sm font-bold text-red-700">
            {fautes.join(" ")}
          </p>
        )}
      </div>
    </fieldset>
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

// ── Le n° de TVA et le registre (v1 `numero_tva` + `vat_lookup`) ──────────────
//
// Pendant la frappe, le numéro se contrôle (forme, clé belge). Valable, il part
// au registre après 400 ms : VIES rend le nom et l'adresse du siège, Recommand
// dit si l'entreprise est sur Peppol. Seuls les champs ENCORE VIDES se
// remplissent ; si le registre dit autre chose, un bouton propose de le
// reprendre. À l'ouverture d'une fiche qui a déjà un numéro, rien ne se
// remplit : on dit seulement ce que le registre sait.

type Paire = { cle: "organisation_name" | "street" | "postal_code" | "city" | "country"; valeur: string };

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

function ChampTva({
  v,
  poser,
  erreurs,
  personne,
  base,
}: {
  v: Champs;
  poser: <K extends keyof Champs>(cle: K, valeur: Champs[K]) => void;
  erreurs: Record<string, string[]>;
  personne: boolean;
  base: "/my/academy/contacts" | "/my/contacts";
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
  if (recherche && (registre.isFetching || enAttente || (!r && !registre.isError))) etat = <span className="text-loam-600">Recherche dans le registre TVA européen…</span>;
  else if (r?.found === true)
    etat = (
      <>
        <span className="text-loam-800">Registre TVA : {r.name || r.vat_number}</span>
        {repris ? (
          <span className="text-loam-600"> · Données du registre reprises.</span>
        ) : (
          remplis && <span className="text-loam-600"> · champs vides remplis</span>
        )}
      </>
    );
  else if (r?.found === false) etat = <span className="text-red-700">Ce numéro n'existe pas dans le registre TVA européen (VIES).</span>;
  else if (r || (recherche && registre.isError)) etat = <span className="text-loam-600">Registre TVA injoignable pour l'instant : remplis l'adresse à la main.</span>;

  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor="contact-vat_number" className="text-sm font-bold text-loam-800">
        N° de TVA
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
        className={entree}
      />
      <p id="aide-vat_number" className="m-0 text-xs text-loam-600">
        Pour une organisation assujettie : BE0790.631.657, ou le numéro d'un autre pays (FR, NL…). Il alimente le listing clients annuel.
      </p>
      <p id="controle-vat_number" className={`m-0 text-sm ${erreurLocale ? "font-bold text-red-700" : "text-lichen-700"}`}>
        {erreurLocale ?? (valable ? `Numéro valable : ${valable}` : "")}
      </p>
      {fautes.length > 0 && (
        <p id="erreur-vat_number" className="m-0 text-sm font-bold text-red-700">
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
              <span className="ml-2 inline-flex items-center rounded-full bg-lichen-100 px-2 py-0.5 font-semibold text-lichen-700">
                Sur Peppol{r.peppol_address ? ` (${r.peppol_address})` : ""}
              </span>
            </>
          )}
          {r?.peppol === false && (
            <>
              <span className="sr-only"> · </span>
              <span className="ml-2 inline-flex items-center rounded-full bg-loam-100 px-2 py-0.5 font-semibold text-loam-700">Pas sur Peppol</span>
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
            className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}
          >
            Reprendre les données du registre
          </button>
        )}
      </div>
    </div>
  );
}
