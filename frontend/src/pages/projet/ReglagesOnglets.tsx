import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import {
  useAfficherOutil,
  useAjouterOutil,
  useOrdonnerOutils,
  useRenommerOutil,
  useRetirerOutil,
  type Outil,
  type ReglagesDuProjet as Donnees,
} from "../../api/projectSettings";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { bouton, boutonSecondaire, carte, champ, etiquette, focus, useAlerte } from "./ecriture";

// Les onglets du projet, d'après la v1 (`projects/edit`) : afficher ou masquer,
// renommer, réordonner (boutons Monter et Descendre, sans glisser-déposer),
// ajouter un outil (messages, tâches, documents, rétrospective, lien externe) et retirer un
// lien externe. Les réglages propres à un outil (adresse, description, options,
// retrait d'un outil vide) ont leur écran : « Réglages de l'outil ».

const titreCarte = "m-0 text-lg font-black text-brand-800";
const erreurDeChamp = "m-0 text-sm font-bold text-red-700";

const refus = (e: unknown, defaut: string) => {
  if (!(e instanceof ApiError)) return defaut;
  switch (e.code) {
    case "project_admins_only":
      return "Seuls les admins du projet, ou du hub, changent ses onglets.";
    case "url_required":
      return "Un lien externe a besoin d'une adresse.";
    case "tool_not_installable":
      return "Cet outil n'est pas proposé dans ce hub.";
    case "tool_not_empty":
      return "Cet outil contient des éléments : il se masque, il ne se retire pas.";
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    default: {
      const messages = (e.details as { error?: { messages?: string[] } }).error?.messages;
      return messages?.length ? `${defaut} ${messages.join(" ")}` : defaut;
    }
  }
};

type Section = { r: Donnees; annoncer: (t: string) => void };

export function Onglets({ r, annoncer }: Section) {
  const ids = useId();
  const titre = useRef<HTMLHeadingElement>(null);
  const afficher = useAfficherOutil(r.projet.id, r.projet.hub_id);
  const ordonner = useOrdonnerOutils(r.projet.id, r.projet.hub_id);
  const renommer = useRenommerOutil(r.projet.id, r.projet.hub_id);
  const retirer = useRetirerOutil(r.projet.id, r.projet.hub_id);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const [enCours, setEnCours] = useState<number | null>(null);
  const [noms, setNoms] = useState<Record<number, string>>({});
  const [aRetirer, setARetirer] = useState<number | null>(null);
  // Annuler la confirmation (bouton ou Échap) rend le focus au bouton « Retirer ».
  const boutonsRetirer = useRef(new Map<number, HTMLButtonElement>());
  const [rendreFocusA, setRendreFocusA] = useState<{ id: number; n: number } | null>(null);
  useEffect(() => {
    if (rendreFocusA) boutonsRetirer.current.get(rendreFocusA.id)?.focus();
  }, [rendreFocusA]);
  const annulerRetrait = (id: number) => {
    setARetirer(null);
    setRendreFocusA((x) => ({ id, n: (x?.n ?? 0) + 1 }));
  };
  // Le focus suit le geste : un bouton Monter ou Descendre garde le sien
  // (l'élément ne change pas, il est clé par id) ; un retrait le rend au titre.
  const nom = (o: Outil) => noms[o.id] ?? o.custom_name;
  const modifies = r.outils.filter((o) => nom(o).trim() !== o.custom_name.trim());

  const basculer = (outil: Outil) => {
    if (afficher.isPending) return;
    setAlerte(null);
    setEnCours(outil.id);
    afficher.mutate(
      { outilId: outil.id, enabled: !outil.enabled },
      {
        onSuccess: () => annoncer(outil.enabled ? `${outil.name} masqué.` : `${outil.name} affiché.`),
        onError: (e) => setAlerte(refus(e, `${outil.name} n'a pas pu être ${outil.enabled ? "masqué" : "affiché"}.`)),
        onSettled: () => setEnCours(null),
      },
    );
  };

  const deplacer = (index: number, sens: -1 | 1) => {
    if (ordonner.isPending) return;
    const cible = index + sens;
    if (cible < 0 || cible >= r.outils.length) return;
    const outil = r.outils[index];
    if (!outil) return;
    const ordre = r.outils.map((o) => o.id);
    ordre.splice(index, 1);
    ordre.splice(cible, 0, outil.id);
    setAlerte(null);
    ordonner.mutate(ordre, {
      onSuccess: () => annoncer(`${outil.name} est en position ${cible + 1} sur ${r.outils.length}.`),
      onError: (e) => setAlerte(refus(e, "L'ordre des onglets n'a pas pu être changé.")),
    });
  };

  const enregistrerNoms = async (e: FormEvent) => {
    e.preventDefault();
    if (renommer.isPending || modifies.length === 0) return;
    setAlerte(null);
    try {
      for (const o of modifies) await renommer.mutateAsync({ outilId: o.id, name: nom(o).trim() });
      setNoms({});
      annoncer(modifies.length === 1 ? "Nom de l'onglet enregistré." : "Noms des onglets enregistrés.");
    } catch (err) {
      setAlerte(refus(err, "Les noms n'ont pas tous pu être enregistrés. Ta saisie est gardée."));
    }
  };

  const retirerLien = (outil: Outil) => {
    if (retirer.isPending) return;
    setAlerte(null);
    retirer.mutate(outil.id, {
      onSuccess: () => {
        setARetirer(null);
        setRendreFocusA(null);
        annoncer(`${outil.name} retiré.`);
        titre.current?.focus();
      },
      onError: (e) => setAlerte(refus(e, `${outil.name} n'a pas pu être retiré.`)),
    });
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${carte} flex flex-col gap-4`}>
      <h2 id={`${ids}-titre`} ref={titre} tabIndex={-1} className={`${titreCarte} focus:outline-none`}>
        Onglets
      </h2>
      <p id={`${ids}-aide`} className="m-0 text-sm text-loam-700">
        Masque les outils dont tu ne te sers pas, renomme-les et choisis leur ordre. Un outil masqué garde tout son contenu. L'onglet Activité reste toujours en place.
      </p>
      {r.outils.length === 0 ? (
        <p className="m-0 text-loam-700">Ce projet n'a encore aucun outil.</p>
      ) : (
        <form onSubmit={enregistrerNoms} className="flex flex-col gap-3">
          <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-describedby={`${ids}-aide`}>
            {r.outils.map((o, i) => (
              <li key={o.id} className="flex flex-col gap-2 rounded-lg border border-loam-900/15 bg-white p-2">
                <div className="flex flex-wrap items-center gap-2">
                  <label className="flex min-h-11 min-w-0 flex-1 basis-48 flex-col justify-center gap-0.5 text-xs text-loam-600">
                    <span className="sr-only">{`Nom de l'onglet ${o.name}`}</span>
                    <input
                      type="text"
                      value={nom(o)}
                      placeholder={o.default_name}
                      onChange={(e) => setNoms((x) => ({ ...x, [o.id]: e.target.value }))}
                      className={champ}
                    />
                  </label>
                  <label className="flex min-h-11 cursor-pointer items-center gap-2 text-[15px] text-loam-800">
                    <input
                      type="checkbox"
                      checked={o.enabled}
                      aria-label={`Afficher ${o.name}`}
                      aria-disabled={afficher.isPending || undefined}
                      onChange={() => basculer(o)}
                      className="h-5 w-5 flex-none accent-brand-600"
                    />
                    <span aria-hidden="true">Afficher</span>
                    {enCours === o.id && <span className="flex-none text-xs text-loam-600">Enregistrement…</span>}
                  </label>
                  <span className="flex flex-none items-center gap-1">
                    <button
                      type="button"
                      aria-label={`Monter ${o.name}`}
                      aria-disabled={i === 0 || ordonner.isPending || undefined}
                      onClick={() => deplacer(i, -1)}
                      className={`${boutonSecondaire} min-w-11 px-2`}
                    >
                      <span aria-hidden="true">↑</span>
                    </button>
                    <button
                      type="button"
                      aria-label={`Descendre ${o.name}`}
                      aria-disabled={i === r.outils.length - 1 || ordonner.isPending || undefined}
                      onClick={() => deplacer(i, 1)}
                      className={`${boutonSecondaire} min-w-11 px-2`}
                    >
                      <span aria-hidden="true">↓</span>
                    </button>
                  </span>
                </div>
                {o.url && <p className="m-0 break-all text-xs text-loam-600">{o.url}</p>}
                <div>
                  <Link to={`/projets/${r.projet.id}/reglages/outils/${o.id}`} className={`inline-flex min-h-11 items-center px-2 text-sm font-bold text-brand-700 underline ${focus}`}>
                    {`Réglages de ${o.name}`}
                  </Link>
                </div>
                {o.removable &&
                  (aRetirer === o.id ? (
                    <ConfirmationEnLigne
                      texte={`Retirer « ${o.name} » du projet ?`}
                      libelle="Retirer"
                      danger
                      envoi={retirer.isPending}
                      onConfirmer={() => retirerLien(o)}
                      onAnnuler={() => annulerRetrait(o.id)}
                      nommeeParLaQuestion
                    />
                  ) : (
                    <div>
                      <button
                        type="button"
                        ref={(el) => {
                          if (el) boutonsRetirer.current.set(o.id, el);
                          else boutonsRetirer.current.delete(o.id);
                        }}
                        onClick={() => setARetirer(o.id)}
                        className={`${bouton} text-red-800 underline`}
                      >
                        {`Retirer ${o.name}`}
                      </button>
                    </div>
                  ))}
              </li>
            ))}
          </ul>
          <div>
            <button type="submit" aria-disabled={renommer.isPending || modifies.length === 0 || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
              {renommer.isPending ? "Enregistrement…" : "Enregistrer les noms"}
            </button>
          </div>
        </form>
      )}
      {r.outils_hors_onglets.length > 0 && <OutilsHorsOnglets r={r} />}
      {r.ajoutables.length > 0 && <AjouterUnOutil r={r} annoncer={annoncer} rendreAuTitre={() => titre.current?.focus()} />}
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-red-50 p-3 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}
    </section>
  );
}

// Le Chat (un lien par salon) et le Calendrier n'ont pas d'onglet : leurs réglages d'instance (nom, abonnement
// d'office d'un salon, tâches datées d'un calendrier, retrait d'une instance vide) s'ouvrent d'ici.
function OutilsHorsOnglets({ r }: { r: Donnees }) {
  const id = useId();
  return (
    <section aria-labelledby={`${id}-titre`} className="flex flex-col gap-2 border-t border-loam-200 pt-4" data-testid="outils-hors-onglets">
      <h3 id={`${id}-titre`} className="m-0 text-base font-black text-brand-800">
        Chat et Calendrier
      </h3>
      <p className="m-0 text-sm text-loam-700">Ces outils n'ont pas d'onglet. Leurs réglages se changent ici : nom, options, retrait quand ils sont vides.</p>
      <ul className="m-0 flex list-none flex-col gap-1 p-0">
        {r.outils_hors_onglets.map((o) => (
          <li key={o.id}>
            <Link to={`/projets/${r.projet.id}/reglages/outils/${o.id}`} className={`inline-flex min-h-11 items-center px-2 text-sm font-bold text-brand-700 underline ${focus}`}>
              {`Réglages de ${o.name}`}
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}

export function AjouterUnOutil({ r, annoncer, rendreAuTitre }: Section & { rendreAuTitre: () => void }) {
  const ids = useId();
  const ajouter = useAjouterOutil(r.projet.id, r.projet.hub_id);
  const champUrl = useRef<HTMLInputElement>(null);
  const [kind, setKind] = useState(r.ajoutables[0]?.kind ?? "");
  const [nom, setNom] = useState("");
  const [url, setUrl] = useState("");
  const [erreurUrl, setErreurUrl] = useState<string | null>(null);
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const choisi = (r.ajoutables.find((a) => a.kind === kind) ?? r.ajoutables[0])!;

  // L'outil ajouté sort de la liste : on garde un choix qui existe encore.
  useEffect(() => {
    const premier = r.ajoutables[0];
    if (premier && !r.ajoutables.some((a) => a.kind === kind)) setKind(premier.kind);
  }, [r.ajoutables, kind]);
  useEffect(() => {
    if (nErreurs > 0) champUrl.current?.focus();
  }, [nErreurs]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    setAlerte(null);
    if (choisi.url_required && !url.trim()) {
      setErreurUrl(choisi.kind === "designer_map" ? "Colle l'adresse de la carte du Designer." : "Colle l'adresse du lien.");
      setNErreurs((n) => n + 1);
      return;
    }
    setErreurUrl(null);
    ajouter.mutate(
      { kind: choisi.kind, ...(nom.trim() ? { name: nom.trim() } : {}), ...(choisi.url_required ? { url: url.trim() } : {}) },
      {
        onSuccess: () => {
          setNom("");
          setUrl("");
          annoncer(`${choisi.label} ajouté.`);
          // Le dernier outil ajoutable vient d'être posé : le formulaire disparaît
          // avec son bouton, le focus revient au titre « Onglets ».
          if (choisi.kind !== "external_link" && r.ajoutables.length === 1) rendreAuTitre();
        },
        onError: (err) => {
          // Une adresse refusée (pas une carte du Designer) se dit sur son champ.
          if (choisi.url_required && err instanceof ApiError && err.status === 422 && err.code === "invalid") {
            setErreurUrl(refus(err, "Cette adresse n'est pas valide."));
            setNErreurs((n) => n + 1);
            return;
          }
          setAlerte(refus(err, `${choisi.label} n'a pas pu être ajouté.`));
        },
      },
    );
  };

  return (
    <form onSubmit={envoyer} noValidate aria-labelledby={`${ids}-titre`} className="flex flex-col gap-3 border-t border-loam-200 pt-4">
      <h3 id={`${ids}-titre`} className="m-0 text-base font-black text-brand-800">
        Ajouter un outil
      </h3>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-kind`} className={etiquette}>
          Outil
        </label>
        <select id={`${ids}-kind`} value={kind} onChange={(e) => setKind(e.target.value)} className={champ}>
          {r.ajoutables.map((a) => (
            <option key={a.kind} value={a.kind}>
              {a.label}
            </option>
          ))}
        </select>
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className={etiquette}>
          Nom (facultatif)
        </label>
        <input id={`${ids}-nom`} type="text" value={nom} onChange={(e) => setNom(e.target.value)} className={champ} />
      </div>
      {choisi.url_required && (
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-url`} className={etiquette}>
            {choisi.kind === "designer_map" ? "URL de la carte sur le Semisto Designer" : "Adresse du lien"}
          </label>
          <input
            ref={champUrl}
            id={`${ids}-url`}
            type="url"
            inputMode="url"
            value={url}
            onChange={(e) => setUrl(e.target.value)}
            aria-invalid={erreurUrl ? true : undefined}
            aria-describedby={erreurUrl ? `${ids}-url-erreur` : undefined}
            className={champ}
          />
          {erreurUrl && (
            <p key={nErreurs} id={`${ids}-url-erreur`} role="alert" className={erreurDeChamp}>
              {erreurUrl}
            </p>
          )}
        </div>
      )}
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-red-50 p-3 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}
      <div>
        <button type="submit" aria-disabled={ajouter.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {ajouter.isPending ? "Ajout…" : "Ajouter"}
        </button>
      </div>
    </form>
  );
}
