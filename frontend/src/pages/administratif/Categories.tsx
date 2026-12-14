import { useEffect, useId, useMemo, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { useQueryClient } from "@tanstack/react-query";
import { messageRefus, refusDe, type Option } from "../../api/administratif";
import {
  creerCategorie,
  deplacerCategorie,
  modifierCategorie,
  rattacherLibelle,
  supprimerCategorie,
  useCategories,
  type Categorie,
  type HorsListe,
  type VueCategories,
} from "../../api/administratifReglages";
import { carte, focus } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { Annonce, boutonDanger, boutonPrincipal, boutonSecondaire, champ, etiquette, Section, useAnnonce, useErreur, usage } from "./ReglagesCommuns";
import { ChoixCherche, chercheurLocal } from "./ChoixCherche";
import { useRetourFocus } from "./Structures";

// Administratif › Catégories (v1 `administratio/finance_categories`) : le
// référentiel des catégories de dépenses et de recettes. Renommer ou
// supprimer une catégorie met à jour les pièces qui la portent (sauf dans un
// exercice clôturé) ; un libellé hors liste s'ajoute à la liste ou rejoint
// une catégorie.

const AUTOMATIQUE =
  "My Semisto pose ce libellé tout seul (frais km, Billit, Stripe, comptoir, inscriptions, devis) : il ne se renomme pas et ne se supprime pas. Tu peux changer son côté, son ordre, ou l'archiver.";

type Gestes = { annoncer: (t: string) => void; retour: (id: string) => void; ouvrir: (id: number | null) => void };

export function Categories() {
  const lentille = useLentilleAdministratif();
  const [params] = useSearchParams();
  const requete = useCategories(params, lentille === true);
  const { texte, annoncer } = useAnnonce();
  const [ouverte, setOuverte] = useState<number | null>(null);
  const retour = useRetourFocus("categories-actives", requete.data);
  const gestes: Gestes = { annoncer, retour, ouvrir: setOuverte };

  return (
    <CadreAdministratif<VueCategories>
      titre="Catégories"
      ecran="finance_categories"
      lentille={lentille}
      requete={requete}
      nonFiltre
      sousTitre={() =>
        "Les catégories proposées à la saisie des dépenses et des recettes. Renommer ou supprimer une catégorie met à jour les pièces qui la portent."
      }
    >
      {(v) => (
        <div className="flex min-w-0 flex-col gap-8">
          <Annonce texte={texte} />
          <Section titre="Ajouter une catégorie" id="categories-ajout">
            <Ajout cotes={v.cotes} annoncer={annoncer} />
          </Section>
          <Section
            titre="Catégories actives"
            id="categories-actives"
            compte={v.actives.length}
            aide="Dans cet ordre dans les listes de saisie. Les flèches montent ou descendent une catégorie ; « Modifier » la renomme, l'archive ou la supprime."
          >
            {v.actives.length === 0 ? (
              <p className={`${carte} m-0 p-4 text-sm text-encre-douce`}>Aucune catégorie pour l'instant. Ajoute la première ci-dessus.</p>
            ) : (
              <ol className="m-0 flex list-none flex-col gap-2 p-0" data-testid="actives">
                {v.actives.map((c) => (
                  <li key={c.id}>
                    <LigneCategorie c={c} vue={v} ouverte={ouverte === c.id} gestes={gestes} />
                  </li>
                ))}
              </ol>
            )}
          </Section>
          {v.hors_liste.length > 0 && (
            <Section
              titre="Hors liste"
              id="categories-hors-liste"
              compte={v.hors_liste.length}
              aide="Libellés tapés sur des pièces mais absents de la liste. Ajoute-les à la liste, ou rattache leurs pièces à une catégorie existante."
            >
              <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="hors-liste">
                {v.hors_liste.map((h) => (
                  <li key={h.libelle}>
                    <LigneHorsListe h={h} actives={v.actives} gestes={gestes} />
                  </li>
                ))}
              </ul>
            </Section>
          )}
          {v.archivees.length > 0 && (
            <Section
              titre="Archivées"
              id="categories-archivees"
              compte={v.archivees.length}
              aide="Plus proposées à la saisie. Les pièces qui les portent restent telles quelles."
            >
              <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="archivees">
                {v.archivees.map((c) => (
                  <li key={c.id}>
                    <LigneCategorie c={c} vue={v} ouverte={ouverte === c.id} gestes={gestes} />
                  </li>
                ))}
              </ul>
            </Section>
          )}
        </div>
      )}
    </CadreAdministratif>
  );
}

const TONS: Record<string, string> = { expense: "bg-tuile-rose text-ton-erreur", revenue: "bg-lichen-100 text-lichen-700" };

function Fleche({ haut }: { haut: boolean }) {
  return (
    <svg
      width="16"
      height="16"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2.4"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d={haut ? "m18 15-6-6-6 6" : "m6 9 6 6 6-6"} />
    </svg>
  );
}

function LigneCategorie({ c, vue, ouverte, gestes }: { c: Categorie; vue: VueCategories; ouverte: boolean; gestes: Gestes }) {
  const client = useQueryClient();
  const panneau = useId();
  const [occupe, setOccupe] = useState(false);
  const deplacer = (direction: "up" | "down") => {
    if (occupe || (direction === "up" ? c.premier : c.dernier)) return;
    setOccupe(true);
    deplacerCategorie(c.id, direction).then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif", "categories"] }).then(() => {
          setOccupe(false);
          gestes.annoncer(r.message);
        }),
      (err) => {
        setOccupe(false);
        gestes.annoncer(messageRefus(refusDe(err), "Le déplacement n'a pas abouti. Réessaie."));
      },
    );
  };
  const petit = `inline-flex min-h-11 min-w-11 items-center justify-center rounded-full text-texte-discret hover:bg-survol-liste aria-disabled:opacity-30 ${focus}`;

  return (
    <article className={`${carte} flex flex-col gap-3 p-3`} data-testid="categorie" data-label={c.label}>
      <div className="flex flex-wrap items-center gap-2">
        {c.enabled && (
          <span className="flex flex-none">
            <button
              id={`monter-${c.id}`}
              type="button"
              aria-label={`Monter « ${c.label} »`}
              aria-disabled={c.premier || occupe || undefined}
              onClick={() => deplacer("up")}
              className={petit}
            >
              <Fleche haut />
            </button>
            <button
              id={`descendre-${c.id}`}
              type="button"
              aria-label={`Descendre « ${c.label} »`}
              aria-disabled={c.dernier || occupe || undefined}
              onClick={() => deplacer("down")}
              className={petit}
            >
              <Fleche haut={false} />
            </button>
          </span>
        )}
        <div className="min-w-0 flex-1 basis-44">
          <h3 className={`m-0 flex flex-wrap items-center gap-2 text-[15px] font-black ${c.enabled ? "text-encre" : "text-texte-discret"}`}>
            <span className="min-w-0 break-words">{c.label}</span>
            <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${TONS[c.kind.cle] ?? "bg-encre/7 text-encre-douce"}`}>{c.kind.libelle}</span>
            {c.system && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Automatique</span>}
          </h3>
          <p className="m-0 mt-0.5 text-xs text-texte-discret">{usage(c.depenses, c.recettes)}</p>
        </div>
        <button
          id={`modifier-categorie-${c.id}`}
          type="button"
          aria-expanded={ouverte}
          aria-controls={panneau}
          aria-label={`Modifier « ${c.label} »`}
          onClick={() => gestes.ouvrir(ouverte ? null : c.id)}
          className={boutonSecondaire}
        >
          {ouverte ? "Fermer" : "Modifier"}
        </button>
      </div>
      {ouverte && (
        <div id={panneau} className="flex flex-col gap-4 border-t border-encre/7 pt-3">
          <Renommer c={c} cotes={vue.cotes} gestes={gestes} />
          <div className="flex flex-wrap items-start justify-between gap-3 border-t border-encre/7 pt-3">
            <Archiver c={c} gestes={gestes} />
            {!c.system && <Supprimer c={c} autres={vue.actives.filter((x) => x.id !== c.id)} gestes={gestes} />}
          </div>
        </div>
      )}
    </article>
  );
}

function Renommer({ c, cotes, gestes }: { c: Categorie; cotes: Option[]; gestes: Gestes }) {
  const client = useQueryClient();
  const [label, setLabel] = useState(c.label);
  const [kind, setKind] = useState(c.kind.cle);
  const [envoi, setEnvoi] = useState(false);
  const e = useErreur();
  const id = useId();
  const pieces = c.depenses + c.recettes;
  useEffect(() => {
    document.getElementById(`${id}-libelle`)?.focus();
  }, [id]);

  const envoyer = (ev: FormEvent) => {
    ev.preventDefault();
    if (envoi) return;
    if (!label.trim()) return e.poser("Le libellé doit être rempli.", { label: ["Le libellé doit être rempli."] });
    setEnvoi(true);
    e.poser(null);
    const champs = c.system ? { kind } : { label: label.trim(), kind };
    modifierCategorie(c.id, champs).then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
          gestes.ouvrir(null);
          gestes.annoncer(r.message);
          gestes.retour(`modifier-categorie-${c.id}`);
        }),
      (err) => {
        setEnvoi(false);
        const refus = refusDe(err);
        e.poser(messageRefus(refus), refus.champs);
      },
    );
  };

  return (
    <form onSubmit={envoyer} noValidate className="flex flex-col gap-2" aria-label={`Renommer « ${c.label} »`}>
      <div className="grid gap-3 sm:grid-cols-[minmax(0,1fr)_16rem]">
        <label className={etiquette}>
          Libellé
          <input
            {...e.attributs("label")}
            id={`${id}-libelle`}
            type="text"
            value={label}
            readOnly={c.system}
            onChange={(ev) => setLabel(ev.target.value)}
            className={`${champ} border-filet-champ ${c.system ? "bg-fond-vide text-texte-discret" : ""}`}
          />
          {e.sous("label")}
        </label>
        <label className={etiquette}>
          S'applique aux
          <select {...e.attributs("kind")} value={kind} onChange={(ev) => setKind(ev.target.value)} className={`${champ} border-filet-champ`}>
            {cotes.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
          {e.sous("kind")}
        </label>
      </div>
      <p className="m-0 text-xs text-texte-discret">
        {c.system
          ? AUTOMATIQUE
          : pieces === 0
            ? "Aucune pièce ne porte encore cette catégorie."
            : `Renommer met aussi à jour ${pieces === 1 ? "la pièce qui porte" : `les ${pieces} pièces qui portent`} cette catégorie (sauf dans un exercice clôturé).`}
      </p>
      {e.bloc}
      <div>
        <button type="submit" aria-disabled={envoi || undefined} className={boutonPrincipal}>
          {envoi ? "Enregistrement…" : "Enregistrer"}
        </button>
      </div>
    </form>
  );
}

function Archiver({ c, gestes }: { c: Categorie; gestes: Gestes }) {
  const client = useQueryClient();
  const [envoi, setEnvoi] = useState(false);
  const e = useErreur();
  return (
    <div className="flex flex-col gap-2">
      <button
        type="button"
        aria-disabled={envoi || undefined}
        onClick={() => {
          if (envoi) return;
          setEnvoi(true);
          modifierCategorie(c.id, { enabled: !c.enabled }).then(
            (r) =>
              client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
                gestes.ouvrir(null);
                gestes.annoncer(r.message);
                gestes.retour(`modifier-categorie-${c.id}`);
              }),
            (err) => {
              setEnvoi(false);
              e.poser(messageRefus(refusDe(err)));
            },
          );
        }}
        className={boutonSecondaire}
      >
        {c.enabled ? "Archiver" : "Réactiver"}
      </button>
      {e.bloc}
    </div>
  );
}

function Supprimer({ c, autres, gestes }: { c: Categorie; autres: Categorie[]; gestes: Gestes }) {
  const client = useQueryClient();
  const pieces = c.depenses + c.recettes;
  const [ouvert, setOuvert] = useState(false);
  const [remplacante, setRemplacante] = useState(autres[0]?.id ?? 0);
  const [envoi, setEnvoi] = useState(false);
  const e = useErreur();
  const id = useId();
  const chercherAutres = useMemo(() => chercheurLocal(autres.map((a) => ({ cle: String(a.id), libelle: a.label }))), [autres]);
  useEffect(() => {
    if (ouvert) (pieces ? document.querySelector<HTMLElement>(`[id="${id}-remplacante"] input`) : document.getElementById(`${id}-confirmer`))?.focus();
  }, [ouvert, pieces, id]);

  if (pieces > 0 && autres.length === 0)
    return (
      <p className="m-0 max-w-sm text-xs text-texte-discret">Des pièces la portent et aucune autre catégorie active ne peut les recevoir : archive-la plutôt.</p>
    );

  const confirmer = () => {
    if (envoi) return;
    setEnvoi(true);
    supprimerCategorie(c.id, pieces ? remplacante : null).then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
          gestes.ouvrir(null);
          gestes.annoncer(r.message);
          gestes.retour(r.resultat === "archived" ? `modifier-categorie-${c.id}` : "categories-actives");
        }),
      (err) => {
        setEnvoi(false);
        e.poser(messageRefus(refusDe(err), "La suppression n'a pas abouti. Réessaie."));
      },
    );
  };

  if (!ouvert)
    return (
      <button
        id={`${id}-ouvrir`}
        type="button"
        onClick={() => setOuvert(true)}
        className={`inline-flex min-h-11 items-center rounded-full border border-danger-500/40 bg-white px-4 text-sm font-bold text-ton-erreur ${focus}`}
      >
        Supprimer
      </button>
    );
  return (
    <div className="flex w-full flex-col gap-2 rounded-xl border border-danger-500/30 bg-tuile-rose p-3">
      {pieces ? (
        <label className={etiquette}>
          Supprimer « {c.label} » et déplacer {pieces === 1 ? "sa pièce" : `ses ${pieces} pièces`} vers
          <div id={`${id}-remplacante`}>
            <ChoixCherche
              valeur={String(remplacante)}
              libelle={autres.find((a) => a.id === remplacante)?.label ?? null}
              chercher={chercherAutres}
              etiquette={`Catégorie qui reçoit les pièces de « ${c.label} »`}
              onChoisir={(cle) => setRemplacante(Number(cle))}
            />
          </div>
        </label>
      ) : (
        <p className="m-0 text-sm text-encre">Supprimer la catégorie « {c.label} » ?</p>
      )}
      {e.bloc}
      <div className="flex flex-wrap gap-2">
        <button id={`${id}-confirmer`} type="button" aria-disabled={envoi || undefined} onClick={confirmer} className={boutonDanger}>
          {envoi ? "Suppression…" : pieces ? "Supprimer et déplacer" : "Supprimer définitivement"}
        </button>
        <button
          type="button"
          onClick={() => {
            setOuvert(false);
            requestAnimationFrame(() => document.getElementById(`${id}-ouvrir`)?.focus());
          }}
          className={boutonSecondaire}
        >
          Annuler
        </button>
      </div>
    </div>
  );
}

function LigneHorsListe({ h, actives, gestes }: { h: HorsListe; actives: Categorie[]; gestes: Gestes }) {
  const client = useQueryClient();
  const [cible, setCible] = useState(actives[0]?.id ?? 0);
  const chercherActives = useMemo(() => chercheurLocal(actives.map((a) => ({ cle: String(a.id), libelle: a.label }))), [actives]);
  const [envoi, setEnvoi] = useState(false);
  const e = useErreur();
  const apres = (p: Promise<{ message: string }>) => {
    if (envoi) return;
    setEnvoi(true);
    p.then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
          gestes.annoncer(r.message);
          gestes.retour(document.getElementById("categories-hors-liste") ? "categories-hors-liste" : "categories-actives");
        }),
      (err) => {
        setEnvoi(false);
        e.poser(messageRefus(refusDe(err)));
      },
    );
  };
  return (
    <article className={`${carte} flex flex-col gap-2 p-3`} data-testid="hors-liste-ligne">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="min-w-0">
          <h3 className="m-0 break-words text-[15px] font-black text-encre">{h.libelle}</h3>
          <p className="m-0 mt-0.5 text-xs text-texte-discret">{usage(h.depenses, h.recettes)}</p>
        </div>
        <div className="flex flex-wrap items-end gap-2">
          <button
            type="button"
            aria-label={`Ajouter « ${h.libelle} » à la liste`}
            aria-disabled={envoi || undefined}
            onClick={() => apres(creerCategorie(h.libelle, h.cote))}
            className={boutonSecondaire}
          >
            Ajouter à la liste
          </button>
          {actives.length > 0 && (
            <>
              <ChoixCherche
                valeur={String(cible)}
                libelle={actives.find((a) => a.id === cible)?.label ?? null}
                chercher={chercherActives}
                etiquette={`Rattacher « ${h.libelle} » à la catégorie`}
                onChoisir={(cle) => setCible(Number(cle))}
                className="w-56 max-w-full"
              />
              <button
                type="button"
                aria-label={`Rattacher « ${h.libelle} » à la catégorie choisie`}
                aria-disabled={envoi || undefined}
                onClick={() => apres(rattacherLibelle(h.libelle, cible))}
                className={boutonSecondaire}
              >
                Rattacher
              </button>
            </>
          )}
        </div>
      </div>
      {e.bloc}
    </article>
  );
}

function Ajout({ cotes, annoncer }: { cotes: Option[]; annoncer: (t: string) => void }) {
  const client = useQueryClient();
  const [label, setLabel] = useState("");
  const [kind, setKind] = useState("both");
  const [envoi, setEnvoi] = useState(false);
  const e = useErreur();
  const envoyer = (ev: FormEvent) => {
    ev.preventDefault();
    if (envoi) return;
    if (!label.trim()) return e.poser("Le libellé doit être rempli.", { label: ["Le libellé doit être rempli."] });
    setEnvoi(true);
    e.poser(null);
    creerCategorie(label.trim(), kind).then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
          setEnvoi(false);
          annoncer(`${r.message} « ${label.trim()} » rejoint la fin de la liste.`);
          setLabel("");
        }),
      (err) => {
        setEnvoi(false);
        const refus = refusDe(err);
        e.poser(messageRefus(refus), refus.champs);
      },
    );
  };
  return (
    <form onSubmit={envoyer} noValidate className={`${carte} flex flex-col gap-3 p-4`} aria-labelledby="categories-ajout">
      <div className="grid gap-3 sm:grid-cols-[minmax(0,1fr)_16rem]">
        <label className={etiquette}>
          Nouvelle catégorie
          <input
            {...e.attributs("label")}
            type="text"
            value={label}
            placeholder="ex. Matériel de pépinière"
            onChange={(ev) => setLabel(ev.target.value)}
            className={`${champ} border-filet-champ`}
          />
          {e.sous("label")}
        </label>
        <label className={etiquette}>
          S'applique aux
          <select value={kind} onChange={(ev) => setKind(ev.target.value)} className={`${champ} border-filet-champ`}>
            {cotes.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
      </div>
      {e.bloc}
      <div>
        <button type="submit" aria-disabled={envoi || undefined} className={boutonPrincipal}>
          {envoi ? "Ajout…" : "Ajouter"}
        </button>
      </div>
    </form>
  );
}
