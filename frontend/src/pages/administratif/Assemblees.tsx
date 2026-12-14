import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { messageRefus, refusDe } from "../../api/administratif";
import {
  enregistrerAssemblee,
  retirerDocument,
  supprimerAssemblee,
  useAssemblees,
  type Assemblee,
  type ListeAssemblees,
} from "../../api/administratifGouvernance";
import { envoyerFichier } from "../../api/envoiDirect";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { champ, etiquette, secondaire } from "./FormulaireDepense";
import { Fermer, avec as avecBase, jour, lienDeRangee } from "./PiecesCommunes";
import { Tiroir } from "../../ui/Tiroir";

// v2 (A18) : les Assemblées générales du hub (v1 `administratio/general_assemblies`).
// La prochaine AG mise en avant avec son compte à rebours, puis les autres de
// la plus récente à la plus ancienne, chacune avec ses documents (convocation,
// PV, comptes). Le tiroir (`?piece=` un id, ou `nouvelle`) crée ou modifie une
// AG : les documents s'AJOUTENT à ceux déjà là, et se retirent un par un. Une
// AG qui a approuvé des comptes ne se supprime pas : le tiroir dit pourquoi.

const BASE = "/administratif/assemblees";
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(BASE, params, changements);

const longue = (iso: string) => {
  const [y, m, d] = iso.split("-").map(Number);
  const texte = new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(
    new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1)),
  );
  return texte.charAt(0).toUpperCase() + texte.slice(1);
};
const compteARebours = (jours: number) => (jours === 0 ? "c'est aujourd'hui" : jours === 1 ? "c'est demain" : `dans ${jours} jours`);
const titreDe = (a: Assemblee) => a.title || `AG du ${jour(a.held_on)}`;
const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

export function Assemblees() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const requete = useAssemblees(params, lentille === true);
  const piece = params.get("piece");
  const [annonce, setAnnonce] = useState("");
  // Après une suppression, le focus va à l'AG voisine (sinon au titre).
  const retourApres = useRef<number | null | undefined>(undefined);
  const fermer = () => naviguer(avec(params, { piece: null }), { replace: true });

  return (
    <CadreAdministratif
      titre="Assemblées générales"
      ecran="general_assemblies"
      lentille={lentille}
      requete={requete}
      sousTitre={() => "Convocations, PV et documents. C'est l'AG qui accepte les nouveaux membres effectifs."}
      actions={() => (
        <Link to={avec(params, { piece: "nouvelle" })} className={`${bouton} bg-[var(--color-pole-heroes)] text-white`}>
          Nouvelle AG
        </Link>
      )}
    >
      {(l) => {
        const toutes = [...(l.prochaine ? [l.prochaine] : []), ...l.lignes];
        const courante = piece === "nouvelle" ? null : toutes.find((a) => a.id === Number(piece)) ?? null;
        return (
          <div className="flex min-w-0 flex-col gap-6" aria-busy={requete.isPlaceholderData || undefined}>
            <p role="status" className="sr-only" data-testid="annonce">
              {annonce}
            </p>
            {l.prochaine && <Prochaine ag={l.prochaine} params={params} plusieurs={l.structures.length > 1} />}
            <section aria-labelledby="ag-historique" className="flex flex-col gap-3">
              <h2 id="ag-historique" className="m-0 text-lg font-black text-encre">
                AG passées et planifiées <span className="text-sm font-bold text-texte-discret">{l.lignes.length}</span>
              </h2>
              {l.lignes.length > 0 ? (
                <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="assemblees">
                  {l.lignes.map((a) => (
                    <li key={a.id} data-cle={a.id} className={`${carte} flex flex-col gap-2 p-4 sm:flex-row sm:items-start sm:justify-between`}>
                      <div className="flex min-w-0 flex-col gap-1">
                        <Link
                          to={avec(params, { piece: String(a.id) })}
                          data-ouvre-tiroir=""
                          className={`inline-flex min-h-11 items-center self-start font-bold text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}
                        >
                          {jour(a.held_on)}
                          <span className="sr-only">, modifier</span>
                        </Link>
                        <span className="text-sm text-encre-douce">
                          {a.title || "Sans titre"}
                          {l.structures.length > 1 && a.structure && ` · ${a.structure.nom}`}
                        </span>
                      </div>
                      <Documents documents={a.documents} />
                    </li>
                  ))}
                </ul>
              ) : l.prochaine ? (
                <p className="m-0 text-sm text-texte-discret">Aucune autre AG inscrite.</p>
              ) : (
                <div className={`${carte} p-6`} data-testid="liste-vide">
                  <h3 className="m-0 text-xl font-black text-encre">Aucune AG pour l'instant</h3>
                  <p className="mb-0 mt-2 text-encre-douce">C'est l'AG qui accepte les nouveaux membres effectifs : planifie la prochaine pour les accueillir.</p>
                  <Link to={avec(params, { piece: "nouvelle" })} className={`${bouton} mt-4 bg-[var(--color-pole-heroes)] text-white`}>
                    Planifier la prochaine AG
                  </Link>
                </div>
              )}
            </section>
            {piece !== null && (piece === "nouvelle" || courante) && (
              <TiroirAssemblee
                key={piece}
                ag={courante}
                liste={l}
                onFermer={fermer}
                annoncer={setAnnonce}
                onSupprimee={(id) => {
                  const ids = toutes.map((a) => a.id);
                  const i = ids.indexOf(id);
                  retourApres.current = ids[i + 1] ?? ids[i - 1] ?? null;
                  fermer();
                }}
                retour={() => {
                  const cible = retourApres.current;
                  if (cible === undefined) return null;
                  retourApres.current = undefined;
                  return document.querySelector<HTMLElement>(`[data-cle="${cible}"] [data-ouvre-tiroir]`) ?? lienDeRangee(null);
                }}
              />
            )}
          </div>
        );
      }}
    </CadreAdministratif>
  );
}

function Prochaine({ ag, params, plusieurs }: { ag: Assemblee & { jours: number }; params: URLSearchParams; plusieurs: boolean }) {
  return (
    <section aria-labelledby="ag-prochaine" data-cle={ag.id} className="flex flex-col gap-2 rounded-2xl border border-ton-succes/20 bg-tuile-pousse p-5" data-testid="prochaine">
      <h2 id="ag-prochaine" className="m-0 text-sm font-bold text-ton-succes">
        Prochaine AG {ag.jours >= 0 && <span className="font-normal">· {compteARebours(ag.jours)}</span>}
      </h2>
      <p className="m-0 flex flex-wrap items-baseline gap-x-3 text-2xl font-black text-encre">
        {longue(ag.held_on)}
        {ag.title && <span className="text-sm font-normal text-encre-douce">{ag.title}</span>}
        {plusieurs && ag.structure && <span className="text-sm font-normal text-encre-douce">{ag.structure.nom}</span>}
      </p>
      {ag.notes && <p className="m-0 max-w-2xl whitespace-pre-line text-sm text-encre-douce">{ag.notes}</p>}
      <div className="flex flex-wrap items-center gap-3">
        <Documents documents={ag.documents} />
        <Link to={avec(params, { piece: String(ag.id) })} data-ouvre-tiroir="" className={secondaire}>
          Modifier l'AG<span className="sr-only"> du {jour(ag.held_on)}</span>
        </Link>
      </div>
    </section>
  );
}

function Documents({ documents }: { documents: Assemblee["documents"] }) {
  if (documents.length === 0) return <span className="text-xs text-texte-discret">Aucun document</span>;
  return (
    <ul className="m-0 flex min-w-0 max-w-full list-none flex-wrap gap-2 p-0" aria-label="Documents">
      {documents.map((d) => (
        <li key={d.id} className="min-w-0 max-w-full">
          <a href={d.url} className={`inline-flex min-h-11 max-w-full items-center rounded-2xl bg-tuile-lavande px-3 py-1 text-xs font-bold text-encre hover:bg-survol-liste ${focus}`}>
            <span className="break-all">{d.nom}</span>
          </a>
        </li>
      ))}
    </ul>
  );
}

// ── Le tiroir : créer ou modifier une AG ─────────────────────────────────────

function TiroirAssemblee({
  ag,
  liste,
  onFermer,
  annoncer,
  onSupprimee,
  retour,
}: {
  ag: Assemblee | null;
  liste: ListeAssemblees;
  onFermer: () => void;
  annoncer: (texte: string) => void;
  onSupprimee: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const client = useQueryClient();
  const titreId = useId();
  const uid = useId();
  const [v, setV] = useState({
    held_on: ag?.held_on ?? aujourdhui(),
    title: ag?.title ?? "",
    notes: ag?.notes ?? "",
    structure_id: String(ag?.structure?.id ?? liste.structure_defaut ?? ""),
  });
  const [fichiers, setFichiers] = useState<File[]>([]);
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<{ texte: string; champs: Record<string, string[]> } | null>(null);
  const [etat, setEtat] = useState("");
  const [confirmer, setConfirmer] = useState<null | "supprimer" | number>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const champFichiers = useRef<HTMLInputElement>(null);
  const declencheur = useRef<HTMLElement | null>(null);
  const [nbRefus, setNbRefus] = useState(0);
  useEffect(() => {
    if (nbRefus) alerte.current?.focus();
  }, [nbRefus]);
  const [focusApres, setFocusApres] = useState<"titre" | "declencheur" | null>(null);
  // « Supprimer l'AG » est remplacé par sa confirmation : annulée, le focus
  // revient au bouton remonté (relu après le rendu), pas au titre.
  const boutonSupprimer = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (!focusApres) return;
    const remonte = confirmer === null && declencheur.current?.dataset.geste === "supprimer" ? boutonSupprimer.current : null;
    (remonte ?? (focusApres === "declencheur" && declencheur.current?.isConnected ? declencheur.current : titre.current))?.focus();
    setFocusApres(null);
  }, [focusApres, ag, confirmer]);

  const relire = () =>
    Promise.all([client.invalidateQueries({ queryKey: ["administratif", "assemblees"] }), client.invalidateQueries({ queryKey: ["administratif", "accueil"] })]);
  const refus = (e: unknown, defaut: string) => {
    const r = refusDe(e);
    setEtat("");
    setErreur({ texte: messageRefus(r, defaut), champs: r.champs ?? {} });
    setNbRefus((n) => n + 1);
  };

  const enregistrer = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    try {
      const documents: string[] = [];
      for (const [i, f] of fichiers.entries()) {
        setEtat(`Envoi du document ${i + 1} sur ${fichiers.length}…`);
        documents.push(await envoyerFichier(f, { hubId: null }));
      }
      setEtat("Enregistrement…");
      await enregistrerAssemblee(ag?.id ?? null, { ...v, documents });
      await relire();
      setEtat("");
      annoncer(ag ? `AG du ${jour(v.held_on)} enregistrée.` : `AG du ${jour(v.held_on)} créée.`);
      if (ag) {
        setFichiers([]);
        if (champFichiers.current) champFichiers.current.value = "";
        setFocusApres("titre");
      } else onFermer();
    } catch (x) {
      refus(x, "L'AG n'a pas pu être enregistrée. Réessaie.");
    } finally {
      setEnvoi(false);
    }
  };

  const retirer = async (documentId: number, nom: string) => {
    if (!ag || envoi) return;
    setEnvoi(true);
    setErreur(null);
    try {
      await retirerDocument(ag.id, documentId);
      await relire();
      setConfirmer(null);
      annoncer(`Document ${nom} retiré.`);
      setFocusApres("titre");
    } catch (x) {
      refus(x, "Le document n'a pas pu être retiré. Réessaie.");
    } finally {
      setEnvoi(false);
    }
  };

  const supprimer = async () => {
    if (!ag || envoi) return;
    setEnvoi(true);
    setErreur(null);
    try {
      await supprimerAssemblee(ag.id);
      client.setQueriesData<ListeAssemblees>({ queryKey: ["administratif", "assemblees"] }, (x) =>
        x ? { ...x, prochaine: x.prochaine?.id === ag.id ? null : x.prochaine, lignes: x.lignes.filter((a) => a.id !== ag.id) } : x,
      );
      void relire();
      annoncer(`AG du ${jour(ag.held_on)} supprimée.`);
      onSupprimee(ag.id);
    } catch (x) {
      refus(x, "L'AG n'a pas pu être supprimée. Réessaie.");
      setEnvoi(false);
    }
  };

  const invalide = (c: string) => (erreur?.champs[c]?.length ? { "aria-invalid": true as const, "aria-describedby": `${titreId}-erreur` } : {});
  const ouvrirConfirmation = (c: "supprimer" | number, b: HTMLElement) => {
    declencheur.current = b;
    setErreur(null);
    setConfirmer(c);
  };
  const annulerConfirmation = () => {
    setConfirmer(null);
    setFocusApres("declencheur");
  };

  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      <article className="flex flex-col" data-testid="fiche-assemblee">
        <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
          <div className="flex justify-end">
            <Fermer onFermer={onFermer} />
          </div>
          <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            {ag ? titreDe(ag) : "Nouvelle AG"}
          </h2>
          <p role="status" className="m-0 mt-2 text-sm text-encre-douce empty:hidden">
            {etat}
          </p>
          {erreur && (
            <p id={`${titreId}-erreur`} ref={alerte} role="alert" tabIndex={-1} className="m-0 mt-2 text-sm font-bold text-alerte focus:outline-none">
              {erreur.texte}
            </p>
          )}
        </header>
        <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
          <form onSubmit={(e) => void enregistrer(e)} noValidate aria-label={ag ? "Modifier l'AG" : "Créer l'AG"} className="flex flex-col gap-4">
            <div className="grid gap-3 sm:grid-cols-2">
              <label className={etiquette}>
                Date de l'AG
                <input type="date" required value={v.held_on} onChange={(e) => setV({ ...v, held_on: e.target.value })} className={`${champ} border-filet-champ`} {...invalide("held_on")} />
              </label>
              <label className={etiquette}>
                Titre (optionnel)
                <input value={v.title} onChange={(e) => setV({ ...v, title: e.target.value })} placeholder="ex. AG ordinaire de printemps" className={`${champ} border-filet-champ`} {...invalide("title")} />
              </label>
              {liste.structures.length > 1 && (
                <label className={`${etiquette} sm:col-span-2`}>
                  Structure
                  <select value={v.structure_id} onChange={(e) => setV({ ...v, structure_id: e.target.value })} className={`${champ} border-filet-champ`} {...invalide("structure")}>
                    {liste.structures.map((s) => (
                      <option key={s.id} value={String(s.id)}>
                        {s.nom}
                      </option>
                    ))}
                  </select>
                </label>
              )}
              <label className={`${etiquette} sm:col-span-2`}>
                Notes (optionnel)
                <textarea value={v.notes} onChange={(e) => setV({ ...v, notes: e.target.value })} rows={4} className={`${champ} border-filet-champ py-2`} />
              </label>
              <label className={`${etiquette} sm:col-span-2`}>
                {ag ? "Ajouter des documents" : "Documents"}
                <input
                  ref={champFichiers}
                  type="file"
                  multiple
                  onChange={(e) => setFichiers(Array.from(e.target.files ?? []))}
                  aria-describedby={`${uid}-docs`}
                  className={`min-h-11 w-full text-sm text-encre-douce file:mr-3 file:min-h-11 file:rounded-full file:border-0 file:bg-tuile-lavande file:px-4 file:font-bold file:text-prune ${focus}`}
                />
                <span id={`${uid}-docs`} className="font-normal text-texte-discret">
                  Convocation, procès-verbal, comptes… Plusieurs fichiers possibles{ag ? " ; ils s'ajoutent à ceux déjà attachés." : "."}
                </span>
              </label>
            </div>
            <div className="flex flex-wrap gap-2">
              <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
                {envoi ? "Enregistrement…" : ag ? "Enregistrer" : "Créer l'AG"}
              </button>
              <button type="button" onClick={onFermer} className={secondaire}>
                Annuler
              </button>
            </div>
          </form>

          {ag && (
            <section aria-labelledby={`${uid}-attaches`}>
              <h3 id={`${uid}-attaches`} className="m-0 mb-2 text-sm font-black text-encre">
                Documents attachés
              </h3>
              {ag.documents.length === 0 ? (
                <p className="m-0 text-sm text-texte-discret">Aucun document.</p>
              ) : (
                <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0 text-sm" data-testid="documents-attaches">
                  {ag.documents.map((d) => (
                    <li key={d.id} className="flex flex-col gap-2 py-2">
                      <div className="flex flex-wrap items-center justify-between gap-2">
                        <a href={d.url} className={`inline-flex min-h-11 min-w-11 items-center break-all font-bold text-[var(--color-pole-heroes)] underline ${focus}`}>
                          {d.nom}
                        </a>
                        <button type="button" aria-expanded={confirmer === d.id} onClick={(e) => ouvrirConfirmation(d.id, e.currentTarget)} className={`${secondaire} text-ton-erreur`}>
                          Retirer<span className="sr-only"> {d.nom}</span>
                        </button>
                      </div>
                      {confirmer === d.id && (
                        <Confirmation texte={`Retirer ${d.nom} de cette AG ?`} libelle="Retirer le document" envoi={envoi} onAnnuler={annulerConfirmation} onConfirmer={() => void retirer(d.id, d.nom)} />
                      )}
                    </li>
                  ))}
                </ul>
              )}
            </section>
          )}

          {ag && (
            <section aria-labelledby={`${uid}-suppression`} className="border-t border-encre/7 pt-4">
              <h3 id={`${uid}-suppression`} className="sr-only">
                Supprimer l'AG
              </h3>
              {ag.suppression ? (
                <p className="m-0 text-sm text-encre-douce" data-testid="suppression-refusee">
                  {ag.suppression}
                </p>
              ) : confirmer === "supprimer" ? (
                <Confirmation texte="Supprimer cette AG et ses documents ?" libelle="Supprimer l'AG" envoi={envoi} onAnnuler={annulerConfirmation} onConfirmer={() => void supprimer()} />
              ) : (
                <button
                  ref={boutonSupprimer}
                  type="button"
                  data-geste="supprimer"
                  onClick={(e) => ouvrirConfirmation("supprimer", e.currentTarget)}
                  className={`${secondaire} text-ton-erreur`}
                >
                  Supprimer l'AG
                </button>
              )}
            </section>
          )}
        </div>
      </article>
    </Tiroir>
  );
}

function Confirmation({ texte, libelle, envoi, onAnnuler, onConfirmer }: { texte: string; libelle: string; envoi: boolean; onAnnuler: () => void; onConfirmer: () => void }) {
  const ref = useRef<HTMLButtonElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <div role="group" aria-label={libelle} className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3">
      <p className="m-0 text-sm text-encre-douce">{texte}</p>
      <div className="flex flex-wrap gap-2">
        <button ref={ref} type="button" aria-disabled={envoi || undefined} onClick={() => !envoi && onConfirmer()} className={`${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}>
          {envoi ? "Envoi…" : libelle}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </div>
  );
}
