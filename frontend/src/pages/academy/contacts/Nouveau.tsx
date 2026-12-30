import { useEffect, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../../api/client";
import {
  useCreerContact,
  useFormulaireContact,
  useModifierContact,
  type FormulaireContact,
  type NouveauContact,
} from "../../../api/academyContact";
import { useCreerContactCrm, useModifierContactCrm } from "../../../api/contacts";
import { ChampTva } from "../../../ui/ChampTva";
import { texteEnHtml } from "../../../api/projectMessage";
import { EditeurDocument } from "../../messagerie/EditeurRiche";
import { envoyerFichier } from "../../../api/envoiDirect";
import { assainir, corpsGardable } from "../../messagerie/riche";
import { bouton, carte, focus, useLentille } from "../annuaire/Cadre";
import { AccesReserve, Ariane, OngletsAcademy } from "./Commun";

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
  website_url: "",
  region: "",
  internship_invited: false,
  send_internship_invitation: false,
  notes: "",
};

// L'ordre des champs à l'écran : la première erreur dans cet ordre prend le focus.
const ORDRE: (keyof Champs | "new_organisation_names")[] = [
  "kind",
  "organisation_name",
  "website_url",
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
const CHAMPS_ORGANISATION: (keyof NouveauContact)[] = ["organisation_name", "website_url"];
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
  const retour = d?.retour ?? (formateur ? { libelle: "Formateur·rices", url: "/app/academy/directory/trainers" } : { libelle: "Réseau Academy", url: "/app/academy/directory/network" });

  return (
    <div className="flex min-w-0 max-w-page flex-col gap-6">
      <Ariane etapes={[retour]} courant={titre} />
      {refuse ? (
        <AccesReserve />
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      ) : requete.isError && !d ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void requete.refetch()} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : d ? (
        <>
          <OngletsAcademy onglets={d.onglets} />
          <div>
            <h1 className="m-0 text-[clamp(1.8rem,6vw,2.6rem)] font-black leading-tight">
              {d.titre}
            </h1>
            <p className="m-0 mt-1.5 max-w-xl text-sm text-encre-douce">{d.aide}</p>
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
  const riches = useMemo(() => d.notes_editable ?? corpsGardable(d.notes_html ?? ""), [d.notes_editable, d.notes_html]);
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
        <div ref={resume} tabIndex={-1} role="alert" className={`rounded-lg border border-alerte/30 bg-tuile-rose p-3 text-sm text-ton-erreur ${focus}`}>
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
        <>
          <Texte id="organisation_name" libelle="Organisation" v={v} poser={poser} erreurs={erreurs} autoComplete="organization" />
          <Texte id="website_url" libelle="Site web" type="url" v={v} poser={poser} erreurs={erreurs} autoComplete="url" placeholder="https://…" aide="Son logo se cherche sur ce site, tout seul." />
        </>
      )}
      <Texte id="email" libelle="Email" type="email" v={v} poser={poser} erreurs={erreurs} autoComplete="email" />
      <Texte id="phone" libelle="Téléphone" type="tel" v={v} poser={poser} erreurs={erreurs} autoComplete="tel" />
      <ChampTva v={v} poser={poser} erreurs={erreurs} personne={personne} base={crm ? "/my/contacts" : "/my/academy/contacts"} />

      <fieldset className="m-0 flex min-w-0 flex-col gap-3 border-0 p-0">
        <legend className="mb-1 p-0 text-sm font-bold text-encre">Adresse de facturation</legend>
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
          <span id="contact-notes-libelle" className="text-sm font-bold text-encre">
            Notes
          </span>
          {riches ? (
            <EditeurDocument
                id="contact-notes"
                label="Notes"
                labelledBy="contact-notes-libelle"
                initial={d.notes_source_html ?? d.notes_html ?? ""}
                televerser={(f) => envoyerFichier(f, { hubId: null })}
                onChange={(html) => {
                  notesHtml.current = html;
                }}
              />
          ) : (
            <>
              <div
                role="group"
                aria-labelledby="contact-notes-libelle"
                className="break-words rounded-lg border border-encre/10 bg-fond-vide/60 px-3 py-2 text-[15px] text-encre"
                dangerouslySetInnerHTML={{ __html: assainir(d.notes_html ?? "", true) }}
              />
              <p className="m-0 text-xs text-texte-discret">
                Ces notes portent un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.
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
        <button type="submit" aria-disabled={enCours || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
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
      <legend className="mb-1 p-0 text-sm font-bold text-encre">Organisations liées</legend>
      <p id="organisations-compte" className="m-0 text-xs text-texte-discret" aria-live="polite">
        {liees.length === 0 ? "Aucune organisation liée." : liees.length === 1 ? "1 organisation liée." : `${liees.length} organisations liées.`}
      </p>
      {organisations.length > 8 && (
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor="contact-filtre-organisations" className="text-sm font-bold text-encre">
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
        <p className="m-0 text-sm text-texte-discret">Aucune organisation dans le hub pour l'instant.</p>
      ) : visibles.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Aucune organisation ne correspond.</p>
      ) : (
        <ul className="m-0 grid max-h-72 list-none grid-cols-1 gap-x-4 overflow-y-auto p-0 sm:grid-cols-2">
          {visibles.map((o) => (
            <li key={o.id}>
              <label htmlFor={`organisation-${o.id}`} className="flex min-h-11 cursor-pointer items-center gap-3 text-[15px] text-encre">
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
        <label htmlFor="contact-new_organisation_names" className="text-sm font-bold text-encre">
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
        <p id="aide-new_organisation_names" className="m-0 text-xs text-texte-discret">
          Noms séparés par des virgules : chacune est créée dans le hub et liée à la personne.
        </p>
        {fautes.length > 0 && (
          <p id="erreur-new_organisation_names" className="m-0 text-sm font-bold text-alerte">
            {fautes.join(" ")}
          </p>
        )}
      </div>
    </fieldset>
  );
}

const entree = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-base sm:text-[15px] aria-[invalid=true]:border-alerte ${focus}`;

type Aria = { "aria-invalid"?: true; "aria-describedby"?: string };

function Champ({ id, libelle, erreurs, aide, children }: { id: string; libelle: string; erreurs: Record<string, string[]>; aide?: string; children: (aria: Aria) => ReactNode }) {
  const fautes = erreurs[id] ?? [];
  const decrit = [aide && `aide-${id}`, fautes.length > 0 && `erreur-${id}`].filter(Boolean).join(" ");
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={`contact-${id}`} className="text-sm font-bold text-encre">
        {libelle}
      </label>
      {children({ "aria-invalid": fautes.length > 0 ? true : undefined, "aria-describedby": decrit || undefined })}
      {aide && (
        <p id={`aide-${id}`} className="m-0 text-xs text-texte-discret">
          {aide}
        </p>
      )}
      {fautes.length > 0 && (
        <p id={`erreur-${id}`} className="m-0 text-sm font-bold text-alerte">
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
      <label htmlFor={`contact-${id}`} className="flex min-h-11 cursor-pointer items-start gap-3 text-sm font-bold text-encre">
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
      <p id={`aide-${id}`} className="m-0 pl-8 text-xs text-texte-discret">
        {aide}
      </p>
      {fautes.length > 0 && (
        <p id={`erreur-${id}`} className="m-0 pl-8 text-sm font-bold text-alerte">
          {fautes.join(" ")}
        </p>
      )}
    </div>
  );
}
