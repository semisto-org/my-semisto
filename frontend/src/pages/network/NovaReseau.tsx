import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import {
  useAjouterDepotReseau,
  useEnregistrerSavoirReseau,
  useNovaReseau,
  useRetirerDepotReseau,
  useRetirerSavoirReseau,
  type DepotReseau,
  type NovaReseau as Donnees,
  type SavoirReseau,
} from "../../api/networkNova";
import { Echec, echecInitial } from "../../ui/Echec";
import { bouton, carte, champ, etiquette, focus, useFocusApres, useRefus } from "../hub/CadreReglages";
import { Confirm } from "../hub/NovaSettings";
import { Announcement, errorReason, useAnnouncement } from "../hub/SimpleSettings";
import { envoyerFichier } from "../../api/envoiDirect";
import { EditeurRiche, type EditeurHandle } from "../messagerie/EditeurRiche";
import { assainir } from "../messagerie/riche";
import { useFocusALArrivee } from "../projet/annonceDArrivee";

// Les savoirs GLOBAUX de Nova (v1 /network/nova_skills), réservés aux
// superadmins : ce qu'on écrit ici part avec Nova dans chaque conversation,
// dans TOUS les hubs ; un hub peut le nuancer chez lui, jamais le réécrire
// d'ici. Et les dépôts GitHub du réseau, dont le jeton s'écrit et ne se relit
// pas. Un seul formulaire à la fois, dans la page.

type Annoncer = (texte: string, refus?: boolean) => void;
type Edition = { savoir: SavoirReseau | null; retour: HTMLElement | null } | null;

const jour = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(`${iso}T12:00:00`));

export function NovaReseau() {
  const requete = useNovaReseau();
  const d = requete.data;
  const echec = echecInitial(requete);
  const refuse = requete.error instanceof ApiError && requete.error.status === 403 && !d;
  const titre = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(d ? "nova-reseau" : echec || refuse ? "erreur" : null, titre);
  const [message, annoncer, alerte] = useAnnouncement();
  const [edition, setEdition] = useState<Edition>(null);
  const focusApres = useFocusApres();
  const fermer = (cible?: () => HTMLElement | null) => {
    const retour = edition?.retour;
    setEdition(null);
    focusApres(cible ?? (() => (retour?.isConnected ? retour : document.querySelector<HTMLElement>('[data-testid="network-nova-skill-new"]'))));
  };

  return (
    <div className="flex min-w-0 max-w-4xl flex-col gap-6" data-testid="network-nova-skills">
      <header className="flex flex-col gap-2">
        <nav aria-label="Fil d'Ariane" className="text-sm text-loam-600">
          <ol className="m-0 flex list-none flex-wrap items-center gap-x-2 p-0">
            <li className="flex items-center gap-x-2">
              <Link to="/network/hubs" className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
                Réseau des hubs
              </Link>
              <span aria-hidden="true">›</span>
            </li>
            <li>
              <span aria-current="page">Savoirs de Nova</span>
            </li>
          </ol>
        </nav>
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-800 focus:outline-none">
          Savoirs de Nova
        </h1>
        <p className="m-0 max-w-2xl text-loam-700">
          Ce que Nova sait dans TOUS les hubs du réseau. Un savoir écrit ici part avec elle dans chaque conversation, partout : un hub peut le nuancer chez lui,
          jamais le réécrire d'ici.
        </p>
      </header>

      {refuse ? (
        <p role="alert" className="m-0 text-loam-800" data-testid="network-nova-refus">
          Cette page est réservée aux superadmins.
        </p>
      ) : echec ? (
        <Echec quoi="les savoirs du réseau" requete={requete} testId="network-nova-echec" />
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement…
        </p>
      ) : d ? (
        <>
          <Announcement message={message} alertRef={alerte} />
          {edition ? (
            <FormulaireSavoir d={d} edition={edition} annoncer={annoncer} fermer={fermer} />
          ) : (
            <button
              type="button"
              onClick={(e) => setEdition({ savoir: null, retour: e.currentTarget })}
              className={`${bouton} self-start bg-brand-600 text-white`}
              data-testid="network-nova-skill-new"
            >
              Ajouter un savoir global
            </button>
          )}
          <Savoirs d={d} ouvrir={(savoir, retour) => setEdition({ savoir, retour })} />
          <Depots d={d} annoncer={annoncer} />
        </>
      ) : null}
    </div>
  );
}

function Savoirs({ d, ouvrir }: { d: Donnees; ouvrir: (s: SavoirReseau, retour: HTMLElement) => void }) {
  return (
    <section aria-labelledby="network-nova-savoirs" className="flex flex-col gap-2">
      <h2 id="network-nova-savoirs" className="m-0 text-lg font-bold text-loam-900">
        Savoirs du réseau
      </h2>
      {d.skills.length === 0 ? (
        <p className="m-0 rounded-xl border border-dashed border-loam-900/20 px-4 py-6 text-center text-loam-700" data-testid="network-nova-skills-empty">
          Aucun savoir global : chaque hub n'a que les siens.
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="network-nova-skills-list">
          {d.skills.map((s) => (
            <li key={s.id} className={`${carte} flex flex-wrap items-center justify-between gap-3 px-4 py-3`} data-testid="network-nova-skill">
              <div className="min-w-0 flex-1">
                <p className="m-0 break-words font-bold text-loam-900">
                  {s.title}{" "}
                  <span className={`text-sm font-normal ${s.enabled ? "text-loam-600" : "text-danger-700"}`} data-testid="network-nova-skill-state">
                    {s.enabled ? "Actif" : "Désactivé"}
                  </span>
                </p>
                {s.usage && <p className="m-0 break-words text-sm text-loam-700">{s.usage}</p>}
                <p className="m-0 text-sm text-loam-600">Modifié le {jour(s.updated_on)}</p>
              </div>
              <button
                type="button"
                onClick={(e) => ouvrir(s, e.currentTarget)}
                className={`${bouton} border border-loam-900/20 text-loam-900`}
                aria-label={`Modifier « ${s.title} »`}
                data-testid="network-nova-skill-edit"
              >
                Modifier
              </button>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function FormulaireSavoir({
  d,
  edition,
  annoncer,
  fermer,
}: {
  d: Donnees;
  edition: NonNullable<Edition>;
  annoncer: Annoncer;
  fermer: (cible?: () => HTMLElement | null) => void;
}) {
  const s = edition.savoir;
  const [titre, setTitre] = useState(s?.title ?? "");
  const [usage, setUsage] = useState(s?.usage ?? "");
  const [actif, setActif] = useState(s ? s.enabled : true);
  // Un corps que l'éditeur ne sait pas garder (une vidéo, un cadre) reste tel quel : il ne se réécrit pas.
  const corpsEnLecture = Boolean(s) && s?.body_source_html == null;
  const corps = useRef(s?.body_source_html ?? "");
  const editeur = useRef<EditeurHandle>(null);
  const [confirmer, setConfirmer] = useState(false);
  const enregistrer = useEnregistrerSavoirReseau();
  const retirer = useRetirerSavoirReseau();
  const refus = useRefus("network-nova-form-error");
  const focusApres = useFocusApres();
  const entete = useRef<HTMLHeadingElement>(null);
  useEffect(() => entete.current?.focus(), []);

  const soumettre = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    if (!titre.trim()) return refus.poser("Donne un titre.", "network-nova-title");
    if (editeur.current?.enCours()) return refus.poser("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    refus.poser(null);
    enregistrer.mutate(
      { id: s?.id ?? null, fields: { title: titre.trim(), usage: usage.trim(), enabled: actif, ...(corpsEnLecture ? {} : { body: corps.current }) } },
      {
        onSuccess: () => {
          annoncer(s ? `« ${titre.trim()} » enregistré.` : `Savoir « ${titre.trim()} » ajouté pour tout le réseau.`);
          fermer();
        },
        onError: (x) => refus.poser(errorReason(x, "Rien n'a été enregistré. Réessaie.")),
      },
    );
  };

  return (
    <form
      onSubmit={soumettre}
      className={`${carte} flex flex-col gap-4 p-5`}
      aria-labelledby="network-nova-form-heading"
      noValidate
      data-testid="network-nova-form"
    >
      <h2 id="network-nova-form-heading" ref={entete} tabIndex={-1} className="m-0 break-words text-lg font-bold text-loam-900 focus:outline-none">
        {s ? `Modifier « ${s.title} »` : "Nouveau savoir du réseau"}
      </h2>
      <p className="m-0 text-sm text-loam-700">Ce savoir vaudra pour tous les hubs.</p>
      <div className="flex flex-col gap-1">
        <label htmlFor="network-nova-title" className={etiquette}>
          Titre
        </label>
        <input
          id="network-nova-title"
          value={titre}
          onChange={(e) => setTitre(e.target.value)}
          {...refus.marque("network-nova-title")}
          className={champ}
          data-testid="network-nova-skill-title"
        />
        {refus.fautif("network-nova-title") && refus.message}
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor="network-nova-usage" className={etiquette}>
          Quand l'utiliser (facultatif)
        </label>
        <input id="network-nova-usage" value={usage} onChange={(e) => setUsage(e.target.value)} className={champ} data-testid="network-nova-skill-usage" />
      </div>
      <div className="flex flex-col gap-1">
        <span id="network-nova-body-label" className={etiquette}>
          Le savoir
        </span>
        <p id="network-nova-body-help" className="m-0 text-sm text-loam-600">
          {d.max_body.toLocaleString("fr-BE")} caractères au plus ; au-delà, découpe en plusieurs savoirs.
        </p>
        {corpsEnLecture && s ? (
          <>
            <div className="break-words rounded-xl border border-loam-900/20 bg-loam-50 p-3 text-loam-800" data-testid="network-nova-body-readonly" dangerouslySetInnerHTML={{ __html: assainir(s.body_html) }} />
            <p className="m-0 text-sm text-loam-600">Ce texte porte un élément que l'éditeur ne sait pas garder (une vidéo ou un cadre intégré) : il reste tel quel.</p>
          </>
        ) : (
          <div className="rounded-xl border border-loam-900/20 bg-white" data-testid="network-nova-skill-body">
            <EditeurRiche
              ref={editeur}
              id="network-nova-body"
              label="Le savoir"
              labelledBy="network-nova-body-label"
              describedBy="network-nova-body-help"
              initial={s?.body_source_html ?? ""}
              televerser={(f) => envoyerFichier(f, { hubId: null })}
              onChange={(html) => {
                corps.current = html;
              }}
            />
          </div>
        )}
      </div>
      <label className="inline-flex min-h-11 items-center gap-2 self-start text-loam-800">
        <input type="checkbox" checked={actif} onChange={(e) => setActif(e.target.checked)} className={`h-5 w-5 accent-brand-600 ${focus}`} />
        Actif
      </label>
      {refus.refus && !refus.refus.champ && <div data-testid="network-nova-error">{refus.message}</div>}
      {confirmer && s ? (
        <Confirm
          text={`Retirer « ${s.title} » de tous les hubs ? Nova ne le saura plus nulle part.`}
          yes="Retirer de tous les hubs"
          pending={retirer.isPending}
          onYes={() =>
            retirer.mutate(s.id, {
              onSuccess: () => {
                annoncer(`« ${s.title} » retiré de tous les hubs.`);
                fermer(() => document.querySelector<HTMLElement>('[data-testid="network-nova-skill-new"]'));
              },
              onError: (x) => {
                setConfirmer(false);
                refus.poser(errorReason(x, "Rien n'a changé. Réessaie."));
              },
            })
          }
          onNo={() => {
            setConfirmer(false);
            focusApres(() => document.querySelector<HTMLElement>('[data-testid="network-nova-skill-remove"]'));
          }}
          testId="network-nova-skill-confirm"
        />
      ) : (
        <div className="flex flex-wrap items-center gap-2">
          <button
            type="submit"
            aria-disabled={enregistrer.isPending}
            className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}
            data-testid="network-nova-skill-submit"
          >
            {enregistrer.isPending ? "Enregistrement…" : s ? "Enregistrer" : "Ajouter"}
          </button>
          <button type="button" onClick={() => fermer()} className={`${bouton} border border-loam-900/20 text-loam-900`}>
            Annuler
          </button>
          {s && (
            <button type="button" onClick={() => setConfirmer(true)} className={`${bouton} ml-auto text-danger-700`} data-testid="network-nova-skill-remove">
              Retirer
            </button>
          )}
        </div>
      )}
    </form>
  );
}

function Depots({ d, annoncer }: { d: Donnees; annoncer: Annoncer }) {
  const [url, setUrl] = useState("");
  const [jeton, setJeton] = useState("");
  const ajouter = useAjouterDepotReseau();
  const refus = useRefus("network-nova-repo-url-error");
  const focusApres = useFocusApres();
  const soumettre = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    if (!/^https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/?$/.test(url.trim()))
      return refus.poser("Indique l'adresse GitHub du dépôt, sous la forme https://github.com/organisation/depot.", "network-nova-repo-url");
    refus.poser(null);
    ajouter.mutate(
      { repo_url: url.trim(), access_token: jeton },
      {
        onSuccess: () => {
          annoncer("Dépôt ajouté pour tout le réseau.");
          setUrl("");
          setJeton("");
        },
        onError: (x) => {
          const raison = errorReason(x, "Le dépôt n'a pas été ajouté. Réessaie.");
          // Un refus de validation (422) parle de l'adresse : il se lit sur le champ.
          if (x instanceof ApiError && x.status === 422) refus.poser(raison, "network-nova-repo-url");
          else annoncer(raison, true);
        },
      },
    );
  };
  return (
    <section aria-labelledby="network-nova-repos" className="flex flex-col gap-3">
      <h2 id="network-nova-repos" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
        Dépôts GitHub du réseau
      </h2>
      <p className="m-0 text-sm text-loam-600">
        Des savoirs chargés depuis un dépôt, après ceux écrits ci-dessus. Un dépôt ajouté ici apparaît dans la section « Globaux réseau » de chaque hub.
      </p>
      {d.repos.length === 0 ? (
        <p className="m-0 text-loam-700" data-testid="network-nova-repos-empty">
          Aucun dépôt global.
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-label="Dépôts du réseau" data-testid="network-nova-repos-list">
          {d.repos.map((r) => (
            <LigneDepot key={r.id} depot={r} annoncer={annoncer} focusApres={focusApres} />
          ))}
        </ul>
      )}
      <form onSubmit={soumettre} className={`${carte} flex flex-col gap-3 p-4 sm:flex-row sm:items-end`} aria-label="Ajouter un dépôt global" noValidate>
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <label htmlFor="network-nova-repo-url" className={etiquette}>
            Adresse du dépôt
          </label>
          <input
            id="network-nova-repo-url"
            type="url"
            value={url}
            onChange={(e) => setUrl(e.target.value)}
            placeholder="https://github.com/organisation/nova-skills"
            {...refus.marque("network-nova-repo-url")}
            className={champ}
            data-testid="network-nova-repo-url"
          />
          {refus.fautif("network-nova-repo-url") && refus.message}
        </div>
        <div className="flex min-w-0 flex-col gap-1 sm:w-56">
          <label htmlFor="network-nova-repo-token" className={etiquette}>
            Jeton (dépôt privé)
          </label>
          <input
            id="network-nova-repo-token"
            type="password"
            autoComplete="off"
            value={jeton}
            onChange={(e) => setJeton(e.target.value)}
            className={champ}
            data-testid="network-nova-repo-token"
          />
        </div>
        <button
          type="submit"
          aria-disabled={ajouter.isPending}
          className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}
          data-testid="network-nova-repo-add"
        >
          Ajouter
        </button>
      </form>
    </section>
  );
}

function LigneDepot({ depot: r, annoncer, focusApres }: { depot: DepotReseau; annoncer: Annoncer; focusApres: ReturnType<typeof useFocusApres> }) {
  const retirer = useRetirerDepotReseau();
  const [confirmer, setConfirmer] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  return (
    <li className={`${carte} flex flex-col gap-2 px-4 py-3`} data-testid="network-nova-repo">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <p className="m-0 min-w-0 flex-1 break-all text-loam-800">
          {r.url}
          {!r.enabled && <span className="ml-2 text-sm text-loam-600">(désactivé)</span>}
          {r.has_token && <span className="ml-2 text-sm text-loam-600">(avec jeton)</span>}
        </p>
        {!confirmer && (
          <button
            ref={declencheur}
            type="button"
            onClick={() => setConfirmer(true)}
            className={`${bouton} border border-loam-900/20 text-loam-900`}
            aria-label={`Retirer le dépôt ${r.url}`}
            data-testid="network-nova-repo-remove"
          >
            Retirer
          </button>
        )}
      </div>
      {confirmer && (
        <Confirm
          text={`Retirer le dépôt ${r.url} de tous les hubs ? Nova n'y chargera plus de savoirs.`}
          yes="Retirer le dépôt"
          pending={retirer.isPending}
          onYes={() =>
            retirer.mutateAsync(r.id).then(
              () => {
                annoncer("Dépôt retiré de tous les hubs.");
                focusApres("network-nova-repos");
              },
              (x: unknown) => {
                setConfirmer(false);
                annoncer(errorReason(x, "Rien n'a changé. Réessaie."), true);
              },
            )
          }
          onNo={() => {
            setConfirmer(false);
            focusApres(() => declencheur.current);
          }}
          testId="network-nova-repo-confirm"
        />
      )}
    </li>
  );
}
