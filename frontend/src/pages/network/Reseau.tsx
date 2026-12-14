import { useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useCreerHub, useHubDuReseau, useReseau, type NouveauHub, type StatsDuHub } from "../../api/hubs";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Echec, echecInitial } from "../../ui/Echec";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { useAnnonceDArrivee, useFocusALArrivee } from "../projet/annonceDArrivee";
import { taille } from "../projet/Documents";

// Le réseau des hubs (v1 /network/hubs), réservé aux superadmins : la table
// des hubs et de leurs agrégats, la fiche d'un hub, et la création d'un hub
// clé-en-main (projet HQ, pôles par défaut, admin initial invité par e-mail).
// Agrégats seulement : jamais le contenu d'un hub (ISC-241).

const titreH1 = "m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none";
const lien = `font-bold text-prune underline ${focus}`;
const champ = `block min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const nombre = new Intl.NumberFormat("fr-BE");

const STATS: { cle: keyof StatsDuHub; libelle: string; testId: string; valeur: (n: number) => string }[] = [
  { cle: "active_members", libelle: "Membres actifs", testId: "stat-active-members", valeur: (n) => nombre.format(n) },
  { cle: "active_projects", libelle: "Projets actifs", testId: "stat-active-projects", valeur: (n) => nombre.format(n) },
  { cle: "recordings_last_30d", libelle: "Activité (30 j)", testId: "stat-recordings-30d", valeur: (n) => nombre.format(n) },
  { cle: "nova_tokens", libelle: "Usage Nova (jetons)", testId: "stat-nova-tokens", valeur: (n) => nombre.format(n) },
  { cle: "storage_bytes", libelle: "Stockage", testId: "stat-storage", valeur: taille },
];

const refusSuperadmin = (err: unknown) => err instanceof ApiError && err.status === 403;

function Refus() {
  return (
    <p role="alert" className="m-0 text-encre" data-testid="reseau-refus">
      Cette page est réservée aux superadmins.
    </p>
  );
}

function Chargement() {
  return (
    <p role="status" className="m-0 text-texte-discret">
      Chargement…
    </p>
  );
}

function Ariane({ ici }: { ici?: string }) {
  return (
    <nav aria-label="Fil d'Ariane" className="text-sm text-texte-discret">
      <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
        <li className="flex items-center gap-x-2">
          {ici ? (
            <Link to="/network/hubs" className={`inline-flex min-h-11 items-center ${lien}`}>
              Réseau des hubs
            </Link>
          ) : (
            <span aria-current="page">Réseau des hubs</span>
          )}
        </li>
        {ici && (
          <li className="flex items-center gap-x-2">
            <span aria-hidden="true">›</span>
            <span aria-current="page">{ici}</span>
          </li>
        )}
      </ol>
    </nav>
  );
}

export function ReseauHubs() {
  const requete = useReseau();
  const d = requete.data;
  const echec = echecInitial(requete);
  const refuse = refusSuperadmin(requete.error) && !d;
  const titre = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(d ? "reseau" : echec || refuse ? "erreur" : null, titre);
  const uid = useId();

  return (
    <div className="flex min-w-0 max-w-6xl flex-col gap-6" data-testid="network-hubs">
      <header className="flex flex-col gap-2">
        <Ariane />
        <div className="flex flex-wrap items-end justify-between gap-3">
          <h1 ref={titre} tabIndex={-1} className={titreH1}>
            Réseau des hubs
          </h1>
          {d && (
            <Link to="/network/hubs/new" className={`${bouton} bg-encre text-white`} data-testid="new-hub">
              Nouveau hub
            </Link>
          )}
        </div>
        <p className="m-0 text-encre-douce">Vue d'ensemble des hubs et de leur activité : agrégats uniquement.</p>
      </header>

      {refuse ? (
        <Refus />
      ) : echec ? (
        <Echec quoi="le réseau des hubs" requete={requete} testId="reseau-echec" />
      ) : requete.isPending ? (
        <Chargement />
      ) : d ? (
        <>
          <p className="m-0 flex flex-wrap gap-x-6 gap-y-1">
            <Link to="/network/nova" className={`inline-flex min-h-11 items-center ${lien}`} data-testid="network-nova-skills-link">
              Savoirs de Nova
            </Link>
            <Link to="/network/impersonations" className={`inline-flex min-h-11 items-center ${lien}`} data-testid="network-impersonations-link">
              Prendre l'identité d'un utilisateur
            </Link>
            <Link to="/network/people-merges" className={`inline-flex min-h-11 items-center ${lien}`} data-testid="network-people-merges-link">
              Fusionner des personnes
            </Link>
          </p>

          {/* ISC-1173 : si le jeton GitHub est posé et sur quel dépôt il pointe, jamais sa valeur. */}
          <section className={`${carte} px-5 py-4`} aria-labelledby={`${uid}-gh`} data-testid="network-builder-github">
            <h2 id={`${uid}-gh`} className="m-0 text-sm font-semibold uppercase tracking-[0.12em] text-texte-discret">
              Fabrication (GitHub)
            </h2>
            <p className="m-0 mt-1 flex flex-wrap items-baseline gap-x-2 text-sm text-encre-douce">
              <strong className={d.github.configured ? "text-prune" : "text-texte-discret"} data-testid="github-state">
                {d.github.configured ? "GitHub : configuré" : "GitHub : non configuré"}
              </strong>
              <span aria-hidden="true">·</span>
              <code className="break-all text-xs text-texte-discret" data-testid="github-repo">
                {d.github.repo}
              </code>
            </p>
            <p className="m-0 mt-1 text-xs text-texte-discret">
              Réglé par les variables d'environnement BUILDER_GITHUB_REPO et BUILDER_GITHUB_TOKEN. Le jeton n'est jamais stocké en base ni affiché ici.
            </p>
          </section>

          <div
            className={`${carte} min-w-0 overflow-x-auto ${focus}`}
            tabIndex={0}
            role="region"
            aria-labelledby={`${uid}-table`}
            data-testid="network-hubs-table"
          >
            <table className="min-w-full border-collapse text-sm">
              <caption id={`${uid}-table`} className="sr-only">
                Hubs du réseau et leurs agrégats
              </caption>
              <thead>
                <tr className="text-left text-xs font-semibold uppercase tracking-wide text-texte-discret">
                  <th scope="col" className="px-4 py-3">
                    Hub
                  </th>
                  {STATS.map((s) => (
                    <th key={s.cle} scope="col" className="px-4 py-3 text-right">
                      {s.libelle}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {d.hubs.map((hub) => (
                  <tr key={hub.id} className="border-t border-encre/7" data-testid="hub-row" data-hub-id={hub.id}>
                    <th scope="row" className="px-4 py-3 text-left font-normal">
                      <Link to={`/network/hubs/${hub.id}`} className={`inline-flex min-h-11 items-center ${lien}`} data-testid="hub-link">
                        {hub.name}
                      </Link>{" "}
                      <span className="text-xs text-texte-discret">{hub.slug}</span>
                    </th>
                    {STATS.map((s) => (
                      <td key={s.cle} className="whitespace-nowrap px-4 py-3 text-right tabular-nums" data-testid={s.testId}>
                        {s.valeur(hub.stats[s.cle])}
                      </td>
                    ))}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </>
      ) : null}
    </div>
  );
}

export function FicheHub() {
  const { id } = useParams();
  const requete = useHubDuReseau(id);
  const hub = requete.data;
  const echec = echecInitial(requete);
  const refuse = refusSuperadmin(requete.error) && !hub;
  const absent = requete.error instanceof ApiError && requete.error.status === 404 && !hub;
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnouncer();
  useAnnonceDArrivee(!!hub, titre, annoncer);
  useFocusALArrivee(hub ? `hub-${hub.id}` : echec || refuse || absent ? "erreur" : null, titre);

  return (
    <div className="flex min-w-0 max-w-4xl flex-col gap-6" data-testid="network-hub" data-hub-id={hub?.id}>
      <header className="flex flex-col gap-2">
        <Ariane ici={hub?.name ?? "Hub"} />
        <div className="flex flex-wrap items-baseline gap-3">
          <h1 ref={titre} tabIndex={-1} className={titreH1} data-testid="hub-name">
            {hub?.name ?? "Hub"}
          </h1>
          {hub && <span className="rounded-full bg-fond-vide px-2.5 py-0.5 text-xs font-medium text-texte-discret ring-1 ring-inset ring-encre/10">{hub.slug}</span>}
        </div>
      </header>

      {refuse ? (
        <Refus />
      ) : absent ? (
        <p role="alert" className="m-0 text-encre" data-testid="hub-absent">
          Ce hub n'existe pas.
        </p>
      ) : echec ? (
        <Echec quoi="ce hub" requete={requete} testId="hub-echec" />
      ) : requete.isPending ? (
        <Chargement />
      ) : hub ? (
        <>
          <dl className="m-0 flex flex-wrap gap-x-6 gap-y-1 text-sm text-encre-douce">
            <div>
              <dt className="inline font-semibold text-texte-discret">Langue :</dt>{" "}
              <dd className="inline">{LANGUES.find((l) => l.valeur === hub.default_locale)?.libelle ?? hub.default_locale}</dd>
            </div>
            <div>
              <dt className="inline font-semibold text-texte-discret">Pays :</dt> <dd className="inline">{hub.country || "non renseigné"}</dd>
            </div>
            <div>
              <dt className="inline font-semibold text-texte-discret">Devise :</dt> <dd className="inline">{hub.currency}</dd>
            </div>
          </dl>

          <ul className="m-0 grid list-none grid-cols-2 gap-4 p-0 sm:grid-cols-3 lg:grid-cols-5">
            {STATS.map((s) => (
              <li key={s.cle} className={`${carte} p-4`} data-testid={s.testId}>
                <p className="m-0 text-xs font-semibold uppercase tracking-wide text-texte-discret">{s.libelle}</p>
                <p className="m-0 mt-1 text-2xl font-semibold tabular-nums text-encre">{s.valeur(hub.stats[s.cle])}</p>
              </li>
            ))}
          </ul>

          <p className="m-0">
            <Link to="/network/impersonations" className={`inline-flex min-h-11 items-center ${lien}`} data-testid="hub-impersonate-link">
              Prendre l'identité d'un utilisateur
            </Link>
          </p>
          <p className="m-0 text-xs text-texte-discret">Cette interface n'affiche que des agrégats : jamais le contenu d'un hub.</p>
        </>
      ) : null}
      <p role="status" className="sr-only" data-testid="hub-annonce">
        {annonce}
      </p>
    </div>
  );
}

const LANGUES = [
  { valeur: "fr", libelle: "Français" },
  { valeur: "en", libelle: "English" },
];
const CHAMPS: (keyof NouveauHub)[] = ["name", "slug", "default_locale", "country", "currency", "admin_email", "admin_name"];
const VIDE: NouveauHub = { name: "", slug: "", default_locale: "fr", country: "", currency: "EUR", admin_email: "", admin_name: "" };

function champsDe(err: unknown) {
  if (!(err instanceof ApiError) || err.status !== 422) return [];
  const f = (err.details.error as { fields?: unknown } | undefined)?.fields;
  return Array.isArray(f) ? CHAMPS.filter((c) => f.includes(c)) : [];
}

function phraseDe(err: unknown) {
  if (err instanceof ApiError) {
    const e = err.details.error as { messages?: unknown } | undefined;
    if (Array.isArray(e?.messages) && e.messages.length) return e.messages.join(" ");
    if (err.status === 403) return "Seuls les superadmins créent un hub.";
  }
  return "Le hub n'a pas été créé : réessaie dans un instant.";
}

export function NouveauHubPage() {
  const navigate = useNavigate();
  const uid = useId();
  const titre = useRef<HTMLHeadingElement>(null);
  const creer = useCreerHub();
  const [saisie, setSaisie] = useState<NouveauHub>(VIDE);
  const [invalides, setInvalides] = useState<(keyof NouveauHub)[]>([]);
  const [erreur, setErreur, erreurN] = useAlertText();
  const refs = useRef(new Map<keyof NouveauHub, HTMLInputElement | HTMLSelectElement>());
  const envoyer = useRef<HTMLButtonElement>(null);
  useFocusALArrivee("nouveau-hub", titre);

  const poser = (c: keyof NouveauHub) => (el: HTMLInputElement | HTMLSelectElement | null) => {
    if (el) refs.current.set(c, el);
    else refs.current.delete(c);
  };
  const changer = (c: keyof NouveauHub) => (e: { target: { value: string } }) => setSaisie((s) => ({ ...s, [c]: e.target.value }));

  const refuser = (champs: (keyof NouveauHub)[], phrase: string) => {
    setInvalides(champs);
    setErreur(phrase);
    const premier = CHAMPS.find((c) => champs.includes(c));
    (premier ? refs.current.get(premier) : envoyer.current)?.focus();
  };

  const soumettre = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    const manquants: (keyof NouveauHub)[] = [];
    const phrases: string[] = [];
    if (!saisie.name.trim()) {
      manquants.push("name");
      phrases.push("Donne un nom au hub.");
    }
    if (!saisie.admin_email.trim()) {
      manquants.push("admin_email");
      phrases.push("Indique l'e-mail de l'admin initial.");
    }
    if (manquants.length) return refuser(manquants, phrases.join(" "));
    setInvalides([]);
    setErreur(null);
    creer.mutate(saisie, {
      onSuccess: (hub) => void navigate(`/network/hubs/${hub.id}`, { state: { annonce: `Hub « ${hub.name} » créé. L'admin initial a reçu son invitation.` } }),
      onError: (err) => refuser(champsDe(err), phraseDe(err)),
    });
  };

  const attributs = (c: keyof NouveauHub) => ({
    id: `${uid}-${c}`,
    ref: poser(c),
    value: saisie[c],
    onChange: changer(c),
    "aria-invalid": invalides.includes(c) || undefined,
    "aria-describedby":
      [invalides.includes(c) && erreur ? `${uid}-erreur` : null, c === "slug" || c === "admin_email" ? `${uid}-${c}-aide` : null].filter(Boolean).join(" ") ||
      undefined,
    className: champ,
  });
  const etiquette = (c: keyof NouveauHub, texte: string, requis = false) => (
    <label htmlFor={`${uid}-${c}`} className="mb-1 block text-sm font-semibold text-encre">
      {texte}
      {requis && <span className="font-normal text-texte-discret"> (obligatoire)</span>}
    </label>
  );

  return (
    <div className="flex min-w-0 max-w-xl flex-col gap-6" data-testid="new-hub-form">
      <header className="flex flex-col gap-2">
        <Ariane ici="Nouveau hub" />
        <h1 ref={titre} tabIndex={-1} className={titreH1}>
          Nouveau hub
        </h1>
        <p className="m-0 text-encre-douce">Un hub clé-en-main : projet HQ, pôles par défaut et un admin invité par e-mail.</p>
      </header>

      <form noValidate onSubmit={soumettre} className={`${carte} flex flex-col gap-4 p-5`}>
        <div>
          {etiquette("name", "Nom", true)}
          <input type="text" autoComplete="off" {...attributs("name")} />
        </div>
        <div>
          {etiquette("slug", "Identifiant (slug)")}
          <input type="text" autoComplete="off" {...attributs("slug")} />
          <p id={`${uid}-slug-aide`} className="m-0 mt-1 text-xs text-texte-discret">
            Laisser vide pour le dériver automatiquement du nom.
          </p>
        </div>
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
          <div className="min-w-0">
            {etiquette("default_locale", "Langue")}
            <select {...attributs("default_locale")}>
              {LANGUES.map((l) => (
                <option key={l.valeur} value={l.valeur} lang={l.valeur}>
                  {l.libelle}
                </option>
              ))}
            </select>
          </div>
          <div className="min-w-0">
            {etiquette("country", "Pays")}
            <input type="text" autoComplete="off" {...attributs("country")} />
          </div>
          <div className="min-w-0">
            {etiquette("currency", "Devise")}
            <input type="text" autoComplete="off" {...attributs("currency")} />
          </div>
        </div>
        <hr className="m-0 border-encre/7" />
        <div>
          {etiquette("admin_email", "E-mail de l'admin initial", true)}
          <input type="email" autoComplete="off" {...attributs("admin_email")} />
          <p id={`${uid}-admin_email-aide`} className="m-0 mt-1 text-xs text-texte-discret">
            Cette personne reçoit une invitation pour poser son mot de passe et devient admin du hub.
          </p>
        </div>
        <div>
          {etiquette("admin_name", "Nom de l'admin")}
          <input type="text" autoComplete="off" {...attributs("admin_name")} />
        </div>
        {erreur && (
          <p key={erreurN} id={`${uid}-erreur`} role="alert" className="m-0 text-sm font-semibold text-alerte">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <button
            ref={envoyer}
            type="submit"
            aria-disabled={creer.isPending || undefined}
            className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}
            data-testid="submit-hub"
          >
            {creer.isPending ? "Création…" : "Créer le hub"}
          </button>
          <Link to="/network/hubs" className={`inline-flex min-h-11 items-center ${lien}`}>
            Annuler
          </Link>
        </div>
      </form>
    </div>
  );
}
