import { useCallback, useEffect, useId, useRef, useState, type FormEvent, type ReactNode, type RefObject } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { messageRefus, refusDe } from "../../api/administratif";
import {
  ajouterEcheance,
  ecarter,
  modifierLigne,
  poserEtat,
  requeteEcheancier,
  retirerLigne,
  toutes,
  useEcheancier,
  type ContenuEcheancier,
  type Echeance,
  type Echeancier as DonneesEcheancier,
  type EtatEcheance,
  type ReponseEcriture,
} from "../../api/administratifEcheancier";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { avec, Fermer, lien, useTitreFiche } from "./PiecesCommunes";
import { Tiroir } from "../../ui/Tiroir";

// v2 (A20) : l'Échéancier d'Administratif (v1 `administratio/deadlines`). Les
// obligations d'UNE structure pour UN exercice, mois par mois : la déclaration
// TVA de chaque trimestre, le listing clients, la clôture, l'AG, le budget, le
// dépôt des comptes, l'impôt, le registre UBO, le Moniteur, les rapports de
// subside, et les échéances propres à la structure. L'état vient du serveur
// (`AdministrativeCalendar`) : déduit des données, ou posé à la main.
//
// Les gestes de la v1 : « Fait » d'un clic sur la ligne, et dans le tiroir de
// l'échéance (`?echeance=`) fait à une date avec une note, sans objet cette
// année, ne concerne pas la structure, remettre à faire, modifier ou supprimer
// une échéance propre. Ajouter une échéance : `?nouvelle=1`. La structure et
// l'exercice sont dans l'adresse.

const BASE = "/administratif/echeancier";
const titreSection = "m-0 text-lg font-black text-encre";
const etiquette = "flex flex-col gap-1 text-sm font-bold text-encre";
const champ = `min-h-11 rounded-xl border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre aria-[invalid=true]:border-alerte ${focus}`;
const secondaire = `${bouton} border border-encre/10 bg-white text-encre hover:bg-survol-liste aria-disabled:opacity-60`;
const principal = `${bouton} bg-encre text-white aria-disabled:opacity-60`;

const TONS: Record<EtatEcheance, string> = {
  done: "bg-tuile-pousse text-ton-succes",
  late: "bg-tuile-rose text-ton-erreur",
  soon: "bg-tuile-ble text-ton-attention",
  todo: "bg-encre/7 text-encre-douce",
  not_applicable: "bg-fond-vide text-texte-discret",
};

const versDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
const jourLong = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(versDate(iso));
const moisCourt = (iso: string) => new Intl.DateTimeFormat("fr-BE", { month: "short", timeZone: "UTC" }).format(versDate(iso)).replace(".", "");
const deuxChiffres = (n: number) => String(n).padStart(2, "0");
function aujourdhui() {
  const d = new Date();
  return `${d.getFullYear()}-${deuxChiffres(d.getMonth() + 1)}-${deuxChiffres(d.getDate())}`;
}

// Le lien d'ouverture d'une échéance dans la liste (les identifiants portent
// des tirets et des chiffres : on compare l'attribut plutôt que d'échapper).
function lienEcheance(id: string | null): HTMLElement | null {
  if (!id) return null;
  return [...document.querySelectorAll<HTMLElement>("[data-ouvre-echeance]")].find((el) => el.dataset.ouvreEcheance === id) ?? null;
}
const titrePage = () => document.querySelector<HTMLElement>("main h1");

// L'échéance voisine (la suivante, sinon la précédente) de celle qui quitte la liste.
function voisineDe(e: ContenuEcheancier, id: string): string | null {
  const ids = toutes(e).map((x) => x.id);
  const i = ids.indexOf(id);
  if (i < 0) return null;
  return ids[i + 1] ?? ids[i - 1] ?? null;
}

// Un élément qui reçoit le focus APRÈS le rendu qui le prépare (aria-invalid
// et aria-describedby posés, bouton revenu) : un effet, jamais le même tic.
function useCibleApresRendu() {
  const [cible, setCible] = useState<{ el: () => HTMLElement | null; n: number } | null>(null);
  useEffect(() => {
    if (!cible) return;
    const el = cible.el();
    if (el?.isConnected) el.focus();
  }, [cible]);
  return useCallback((el: () => HTMLElement | null) => setCible((c) => ({ el, n: (c?.n ?? 0) + 1 })), []);
}

// L'alerte d'un refus : rendue avec tabIndex -1, focalisée par un effet à
// chaque refus (un compteur), même quand le message ne change pas.
function useAlerte() {
  const ref = useRef<HTMLParagraphElement>(null);
  const [n, setN] = useState(0);
  useEffect(() => {
    if (n) ref.current?.focus();
  }, [n]);
  return [ref, () => setN((x) => x + 1)] as const;
}

export function Echeancier() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const client = useQueryClient();
  const lentille = useLentilleAdministratif();
  const requete = useEcheancier(params, lentille === true);
  const chemin = requeteEcheancier(params);
  const [annonce, setAnnonce] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const [alerte, signaler] = useAlerte();
  const [enCours, setEnCours] = useState<string | null>(null);
  const cibler = useCibleApresRendu();
  // Où rendre le focus quand le tiroir se ferme sur une échéance qui a quitté
  // la liste (écartée, supprimée) ou qui vient d'y entrer (ajoutée).
  const retourTiroir = useRef<string | null>(null);
  const ouverte = params.get("echeance");
  const nouvelle = params.get("nouvelle") === "1";
  const aller = (changements: Record<string, string | null>) => naviguer(avec(BASE, params, changements), { replace: true });

  const appliquer = (r: ReponseEcriture) => {
    client.setQueryData<DonneesEcheancier>(["administratif", "echeancier", chemin], (d) => (d ? { ...d, ...r.echeancier } : d));
    void client.invalidateQueries({ queryKey: ["administratif", "accueil"] });
    setErreur(null);
    setAnnonce(r.message);
  };

  const refuser = (err: unknown, defaut: string) => {
    setAnnonce("");
    setErreur(messageRefus(refusDe(err), defaut));
    signaler();
  };

  return (
    <CadreAdministratif
      titre="Échéancier"
      ecran="deadlines"
      lentille={lentille}
      requete={requete}
      structureRequise
      sousTitre={(e) => e.sous_titre}
      actions={(e) =>
        e.structure ? (
          <Link to={avec(BASE, params, { nouvelle: "1", echeance: null })} className={`${bouton} bg-encre text-white`} data-testid="ajouter">
            Ajouter une échéance
          </Link>
        ) : null
      }
    >
      {(e) => {
        const structure = e.structure;
        const annee = e.exercice.annee;
        // Le « Fait » d'un clic : fait aujourd'hui, comme le bouton de la ligne v1.
        const faitRapide = async (x: Echeance) => {
          if (!structure || enCours) return;
          setEnCours(x.id);
          setAnnonce("Enregistrement…");
          try {
            appliquer(await poserEtat(structure.id, annee, x, { status: "done" }));
            // Le bouton disparaît avec l'état : le focus va au titre de la ligne.
            cibler(() => lienEcheance(x.id) ?? titrePage());
          } catch (err) {
            refuser(err, "L'échéance n'a pas pu être marquée faite. Réessaie.");
          } finally {
            setEnCours(null);
          }
        };
        const reactiver = async (cle: string, ligne: number) => {
          if (enCours) return;
          setEnCours(cle);
          setAnnonce("Enregistrement…");
          try {
            appliquer(await retirerLigne(ligne, annee));
            cibler(() => lienEcheance(cle) ?? titrePage());
          } catch (err) {
            refuser(err, "L'obligation n'a pas pu être réactivée. Réessaie.");
          } finally {
            setEnCours(null);
          }
        };
        const item = ouverte ? (toutes(e).find((x) => x.id === ouverte) ?? null) : null;
        return (
          <div className="flex min-w-0 flex-col gap-8" aria-busy={requete.isPlaceholderData || undefined}>
            <p role="status" className="sr-only" data-testid="annonce">
              {requete.isPlaceholderData ? "Mise à jour de la page…" : annonce}
            </p>
            {erreur && (
              <p ref={alerte} role="alert" tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
                {erreur}
              </p>
            )}
            {e.aucune_structure ? (
              <p className={`${carte} m-0 p-6 text-encre`} data-testid="aucune-structure">
                {e.aucune_structure}
              </p>
            ) : (
              <>
                <Compteurs e={e} />
                {e.franchise && (
                  <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce" data-testid="franchise">
                    {e.franchise}
                  </p>
                )}
                <div className="flex flex-col gap-6" data-testid="echeances">
                  {e.mois.map((m) => (
                    <section key={m.cle} aria-labelledby={`mois-${m.cle}`}>
                      <h2 id={`mois-${m.cle}`} className="mb-2 mt-0 text-sm font-bold text-texte-discret">
                        {m.libelle}
                      </h2>
                      <ul className={`${carte} m-0 list-none divide-y divide-encre/7 p-0`}>
                        {m.echeances.map((x) => (
                          <Ligne
                            key={x.id}
                            x={x}
                            vers={avec(BASE, params, { echeance: x.id, nouvelle: null })}
                            enCours={enCours === x.id}
                            onFait={() => void faitRapide(x)}
                          />
                        ))}
                      </ul>
                    </section>
                  ))}
                </div>
                {e.ecartees.length > 0 && structure && (
                  <section aria-labelledby="ecartees-titre" data-testid="ecartees">
                    <h2 id="ecartees-titre" className={titreSection}>
                      Ne concerne pas {structure.nom}
                    </h2>
                    <p className="mb-2 mt-1 text-sm text-texte-discret">Ces obligations ont été écartées pour la structure, tous exercices confondus.</p>
                    <ul className="m-0 list-none divide-y divide-encre/7 rounded-[22px] border border-dashed border-encre/10 bg-white p-0">
                      {e.ecartees.map((x) => (
                        <li key={x.cle} className="flex flex-wrap items-center justify-between gap-2 px-4 py-2 text-sm text-encre-douce">
                          <span>{x.libelle}</span>
                          {x.ligne_id !== null && (
                            <button
                              type="button"
                              aria-disabled={enCours === x.cle || undefined}
                              onClick={() => void reactiver(x.cle, x.ligne_id!)}
                              aria-label={`Réactiver : ${x.libelle}`}
                              className={secondaire}
                            >
                              Réactiver
                            </button>
                          )}
                        </li>
                      ))}
                    </ul>
                  </section>
                )}
              </>
            )}
            {ouverte && structure && (
              <Tiroir
                titreId="echeance-titre"
                onFermer={() => aller({ echeance: null })}
                retour={() => {
                  const id = retourTiroir.current;
                  retourTiroir.current = null;
                  return id ? (lienEcheance(id) ?? titrePage()) : null;
                }}
              >
                <FicheEcheance
                  key={ouverte}
                  x={item}
                  structure={structure}
                  annee={annee}
                  onFermer={() => aller({ echeance: null })}
                  onEnregistre={appliquer}
                  onDisparue={(r) => {
                    retourTiroir.current = voisineDe(e, ouverte);
                    aller({ echeance: null });
                    appliquer(r);
                  }}
                />
              </Tiroir>
            )}
            {nouvelle && structure && (
              <Tiroir
                titreId="nouvelle-titre"
                onFermer={() => aller({ nouvelle: null })}
                retour={() => {
                  const id = retourTiroir.current;
                  retourTiroir.current = null;
                  return id ? lienEcheance(id) : null;
                }}
              >
                <FormNouvelle
                  structure={structure}
                  annee={annee}
                  onFermer={() => aller({ nouvelle: null })}
                  onAjoutee={(r) => {
                    const avant = new Set(toutes(e).map((x) => x.id));
                    retourTiroir.current = toutes(r.echeancier).find((x) => !avant.has(x.id))?.id ?? null;
                    aller({ nouvelle: null });
                    appliquer(r);
                  }}
                />
              </Tiroir>
            )}
          </div>
        );
      }}
    </CadreAdministratif>
  );
}

// ── Les compteurs ────────────────────────────────────────────────────────────

function Compteurs({ e }: { e: ContenuEcheancier }) {
  const [params] = useSearchParams();
  const c = e.compteurs;
  const p = e.prochaine;
  return (
    <div className="grid gap-4 sm:grid-cols-3" data-testid="compteurs">
      <div className={`${carte} flex flex-col gap-1 p-4`}>
        <p className="m-0 text-sm font-bold text-texte-discret">Faites</p>
        <p className="m-0 text-2xl font-black tabular-nums text-encre" data-testid="compteur-faites">
          {c.faites}
        </p>
        <div
          role="progressbar"
          aria-label="Part de l'exercice faite"
          aria-valuemin={0}
          aria-valuemax={100}
          aria-valuenow={c.progression}
          className="mt-2 h-1.5 overflow-hidden rounded-full bg-tuile-lavande"
        >
          <div className="h-full rounded-full bg-data-recettes" style={{ width: `${c.progression}%` }} />
        </div>
        <p className="m-0 text-xs text-texte-discret">{c.progression} % de l'exercice</p>
      </div>
      <div className={`${carte} flex flex-col gap-1 p-4`}>
        <p className="m-0 text-sm font-bold text-texte-discret">À faire</p>
        <p className="m-0 text-2xl font-black tabular-nums text-encre" data-testid="compteur-a-faire">
          {c.a_faire}
        </p>
        {c.en_retard > 0 && (
          <p className="m-0 text-xs font-bold text-ton-erreur" data-testid="compteur-retard">
            dont {c.en_retard} en retard
          </p>
        )}
      </div>
      <div className={`${carte} flex flex-col gap-1 p-4`}>
        <p className="m-0 text-sm font-bold text-texte-discret">Prochaine échéance</p>
        {p ? (
          <>
            <Link
              to={avec(BASE, params, { echeance: p.id, nouvelle: null })}
              className={`inline-flex min-h-11 items-center text-base ${lien}`}
              data-testid="prochaine"
            >
              {p.titre}
            </Link>
            {p.echeance && <p className="m-0 text-xs text-texte-discret">Échéance le {jourLong(p.echeance)}</p>}
          </>
        ) : (
          <p className="m-0 text-base font-bold text-ton-succes" data-testid="prochaine">
            Tout est fait
          </p>
        )}
      </div>
    </div>
  );
}

// ── Une échéance de la liste ────────────────────────────────────────────────

function DateEcheance({ iso }: { iso: string | null }) {
  return (
    <span aria-hidden="true" className="flex h-12 w-12 flex-none flex-col items-center justify-center rounded-xl border border-encre/10">
      {iso ? (
        <>
          <span className="text-lg font-black leading-none tabular-nums text-encre">{versDate(iso).getUTCDate()}</span>
          <span className="text-xs font-bold text-texte-discret">{moisCourt(iso)}</span>
        </>
      ) : (
        <span className="text-center text-xs leading-tight text-texte-discret">Sans date</span>
      )}
    </span>
  );
}

function Etat({ x }: { x: Echeance }) {
  return (
    <span className={`inline-flex flex-none items-center gap-1 rounded-full px-2 text-xs font-bold leading-5 ${TONS[x.etat]}`} data-testid="etat">
      {x.etat === "done" && <span aria-hidden="true">✓</span>}
      {x.etat_libelle}
    </span>
  );
}

function Ligne({ x, vers, enCours, onFait }: { x: Echeance; vers: string; enCours: boolean; onFait: () => void }) {
  const barre = x.etat === "not_applicable";
  return (
    <li
      className={`flex flex-wrap items-start gap-3 px-4 py-3 sm:flex-nowrap sm:items-center ${barre ? "opacity-70" : ""}`}
      data-testid="echeance"
      data-etat={x.etat}
      data-cle={x.cle}
    >
      <DateEcheance iso={x.echeance} />
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-center gap-x-2">
          <Link
            to={vers}
            data-ouvre-echeance={x.id}
            className={`inline-flex min-h-11 items-center text-left font-bold text-encre underline-offset-2 hover:underline ${barre ? "line-through decoration-encre/40" : "no-underline"} ${focus}`}
          >
            {x.titre}
            {x.echeance && <span className="sr-only">, échéance le {jourLong(x.echeance)}</span>}
          </Link>
          <Etat x={x} />
        </div>
        {(x.detail || x.aide) && (
          <p className="m-0 text-xs text-texte-discret">
            {x.detail && <span className="font-bold text-encre-douce">{x.detail}</span>}
            {x.detail && x.aide ? " · " : null}
            {x.aide}
          </p>
        )}
        {x.provenance && (
          <p className="m-0 mt-0.5 text-xs text-texte-discret" data-testid="provenance">
            {x.provenance}
          </p>
        )}
        {x.note && <p className="m-0 mt-0.5 text-xs italic text-texte-discret">{x.note}</p>}
      </div>
      <div className="flex w-full flex-none items-center gap-2 pl-[3.75rem] sm:w-auto sm:pl-0">
        {x.lien && (
          <Lien url={x.lien} aria-label={`Ouvrir : ${x.titre}`} className={`inline-flex min-h-11 items-center px-1 text-sm ${lien}`}>
            Ouvrir
          </Lien>
        )}
        {x.gestes.fait && (
          <button
            type="button"
            onClick={onFait}
            aria-disabled={enCours || undefined}
            aria-label={`${enCours ? "Enregistrement" : "Fait"} : ${x.titre}`}
            className={secondaire}
            data-testid="fait-rapide"
          >
            <span aria-hidden="true">✓</span>&nbsp;{enCours ? "Enregistrement…" : "Fait"}
          </button>
        )}
      </div>
    </li>
  );
}

// ── Le tiroir d'une échéance ─────────────────────────────────────────────────

type Geste = "fait" | "modifier" | "supprimer";
type Structure = { id: number; nom: string };

function FicheEcheance({
  x,
  structure,
  annee,
  onFermer,
  onEnregistre,
  onDisparue,
}: {
  x: Echeance | null;
  structure: Structure;
  annee: number;
  onFermer: () => void;
  onEnregistre: (r: ReponseEcriture) => void;
  onDisparue: (r: ReponseEcriture) => void;
}) {
  const titre = useTitreFiche();
  const [geste, setGeste] = useState<Geste | null>(null);
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [alerte, signaler] = useAlerte();
  const cibler = useCibleApresRendu();
  const boutons = useRef<Partial<Record<Geste, HTMLButtonElement | null>>>({});

  if (!x) {
    return (
      <div className="flex flex-col gap-3 p-6">
        <div className="flex justify-end">
          <Fermer onFermer={onFermer} />
        </div>
        <h2 id="echeance-titre" ref={titre} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          Échéance introuvable
        </h2>
        <p className="m-0 text-encre-douce">Cette échéance n'est pas dans l'échéancier de cet exercice.</p>
      </div>
    );
  }

  // Le geste refermé (annulé ou fait), le focus revient à son bouton s'il est
  // encore là, sinon au titre de la fiche.
  const refermer = (g: Geste | null) => {
    setGeste(null);
    cibler(() => (g && boutons.current[g]?.isConnected ? boutons.current[g]! : titre.current));
  };
  const echec = (err: unknown, defaut: string) => {
    setErreur(messageRefus(refusDe(err), defaut));
    signaler();
  };
  const agir = async (action: () => Promise<ReponseEcriture>, defaut: string, apres: (r: ReponseEcriture) => void) => {
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    try {
      apres(await action());
    } catch (err) {
      echec(err, defaut);
    } finally {
      setEnvoi(false);
    }
  };
  const etat = (status: "done" | "not_applicable" | "todo", extra: { done_on?: string; notes?: string } = {}) =>
    agir(
      () => poserEtat(structure.id, annee, x, { status, ...extra }),
      "L'échéance n'a pas pu être enregistrée. Réessaie.",
      (r) => {
        onEnregistre(r);
        refermer(null);
      },
    );
  const ouvrir = (g: Geste) => {
    setErreur(null);
    setGeste(g);
  };
  const toggle = (g: Geste, libelle: string, danger = false) => (
    <button
      ref={(el) => {
        boutons.current[g] = el;
      }}
      type="button"
      aria-expanded={geste === g}
      onClick={() => (geste === g ? refermer(g) : ouvrir(g))}
      className={danger ? `${bouton} border-2 border-alerte bg-white text-alerte hover:bg-tuile-rose` : secondaire}
    >
      {libelle}
    </button>
  );

  return (
    <div className="flex flex-col gap-5 p-6" data-testid="fiche-echeance">
      <div className="flex items-start justify-between gap-3">
        <div className="flex min-w-0 flex-col gap-1">
          <p className="m-0 text-sm text-texte-discret">{x.echeance ? `Échéance le ${jourLong(x.echeance)}` : "Sans date"}</p>
          <h2 id="echeance-titre" ref={titre} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
            {x.titre}
          </h2>
          <div>
            <Etat x={x} />
          </div>
        </div>
        <Fermer onFermer={onFermer} />
      </div>

      <dl className="m-0 flex flex-col gap-2 text-sm">
        {x.detail && (
          <div>
            <dt className="font-bold text-encre">{x.propre ? "Note" : "D'après les données"}</dt>
            <dd className="m-0 text-encre-douce">{x.detail}</dd>
          </div>
        )}
        {x.aide && (
          <div>
            <dt className="font-bold text-encre">Ce qu'il faut faire</dt>
            <dd className="m-0 text-encre-douce">{x.aide}</dd>
          </div>
        )}
        {x.provenance && (
          <div>
            <dt className="font-bold text-encre">État</dt>
            <dd className="m-0 text-encre-douce">{x.provenance}</dd>
          </div>
        )}
        {x.note && (
          <div>
            <dt className="font-bold text-encre">Note</dt>
            <dd className="m-0 italic text-encre-douce">{x.note}</dd>
          </div>
        )}
      </dl>
      {x.lien && (
        <p className="m-0">
          <Lien url={x.lien} className={`inline-flex min-h-11 items-center text-sm ${lien}`}>
            Ouvrir l'écran de cette échéance
          </Lien>
        </p>
      )}

      <div className="flex flex-wrap gap-2" data-testid="gestes">
        {x.gestes.fait && toggle("fait", "Marquer fait")}
        {x.gestes.sans_objet && (
          <button type="button" aria-disabled={envoi || undefined} onClick={() => void etat("not_applicable")} className={secondaire}>
            Sans objet cette année
          </button>
        )}
        {x.gestes.ecarter && (
          <button
            type="button"
            aria-disabled={envoi || undefined}
            onClick={() => void agir(() => ecarter(structure.id, annee, x.cle), "L'obligation n'a pas pu être écartée. Réessaie.", onDisparue)}
            className={secondaire}
          >
            Ne concerne pas {structure.nom}
          </button>
        )}
        {x.gestes.rouvrir && (
          <button
            type="button"
            aria-disabled={envoi || undefined}
            onClick={() =>
              void (x.propre
                ? etat("todo")
                : agir(
                    () => retirerLigne(x.ligne_id!, annee),
                    "L'échéance n'a pas pu être remise à faire. Réessaie.",
                    (r) => {
                      onEnregistre(r);
                      refermer(null);
                    },
                  ))
            }
            className={secondaire}
          >
            Remettre à faire
          </button>
        )}
        {x.gestes.modifier && toggle("modifier", "Modifier")}
        {x.gestes.supprimer && toggle("supprimer", "Supprimer", true)}
      </div>

      {erreur && (
        <p ref={alerte} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {erreur}
        </p>
      )}

      {geste === "fait" && (
        <FormFait
          x={x}
          envoi={envoi}
          onAnnuler={() => refermer("fait")}
          onEnvoyer={(v) => void etat("done", x.propre ? { done_on: v.done_on } : { done_on: v.done_on, notes: v.notes })}
        />
      )}
      {geste === "modifier" && x.ligne_id !== null && (
        <FormEcheance
          titre="Modifier l'échéance"
          libelle="Enregistrer"
          initial={{ title: x.titre, due_on: x.echeance ?? "", notes: x.detail ?? "" }}
          onAnnuler={() => refermer("modifier")}
          onEnvoyer={(v) => modifierLigne(x.ligne_id!, v)}
          onEnregistre={(r) => {
            onEnregistre(r);
            refermer("modifier");
          }}
        />
      )}
      {geste === "supprimer" && x.ligne_id !== null && (
        <FormConfirmation
          titre="Supprimer l'échéance"
          texte={`« ${x.titre} » quittera l'échéancier de cet exercice.`}
          libelle="Supprimer cette échéance"
          envoi={envoi}
          onAnnuler={() => refermer("supprimer")}
          onConfirmer={() => void agir(() => retirerLigne(x.ligne_id!, annee), "L'échéance n'a pas pu être supprimée. Réessaie.", onDisparue)}
        />
      )}
    </div>
  );
}

// Un formulaire du tiroir : son titre, et le focus sur son premier champ (ou
// sur son bouton quand il n'a pas de champ) à l'ouverture.
function Formulaire({ titre, onSubmit, children }: { titre: string; onSubmit: (e: FormEvent) => void; children: ReactNode }) {
  const id = useId();
  const ref = useRef<HTMLFormElement>(null);
  useEffect(() => {
    ref.current?.querySelector<HTMLElement>("input, textarea, button[type=submit]")?.focus();
  }, []);
  return (
    <form ref={ref} onSubmit={onSubmit} aria-labelledby={id} noValidate className="flex flex-col gap-3 rounded-2xl border border-encre/10 p-4">
      <h3 id={id} className="m-0 text-base font-black text-encre">
        {titre}
      </h3>
      {children}
    </form>
  );
}

function Boutons({ envoi, libelle, onAnnuler, danger = false }: { envoi: boolean; libelle: string; onAnnuler: () => void; danger?: boolean }) {
  return (
    <div className="flex flex-wrap gap-2">
      <button type="submit" aria-disabled={envoi || undefined} className={danger ? `${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60` : principal}>
        {envoi ? "Enregistrement…" : libelle}
      </button>
      <button type="button" onClick={onAnnuler} className={secondaire}>
        Annuler
      </button>
    </div>
  );
}

function FormFait({
  x,
  envoi,
  onAnnuler,
  onEnvoyer,
}: {
  x: Echeance;
  envoi: boolean;
  onAnnuler: () => void;
  onEnvoyer: (v: { done_on: string; notes: string }) => void;
}) {
  const [v, setV] = useState({ done_on: aujourdhui(), notes: x.propre ? "" : (x.note ?? "") });
  return (
    <Formulaire
      titre="Marquer fait"
      onSubmit={(e) => {
        e.preventDefault();
        if (!envoi) onEnvoyer(v);
      }}
    >
      <label className={etiquette}>
        Fait le
        <input type="date" value={v.done_on} onChange={(e) => setV({ ...v, done_on: e.target.value })} className={champ} />
      </label>
      {!x.propre && (
        <label className={etiquette}>
          Note
          <input value={v.notes} onChange={(e) => setV({ ...v, notes: e.target.value })} className={champ} />
        </label>
      )}
      <Boutons envoi={envoi} libelle="Enregistrer" onAnnuler={onAnnuler} />
    </Formulaire>
  );
}

function FormConfirmation({
  titre,
  texte,
  libelle,
  envoi,
  onAnnuler,
  onConfirmer,
}: {
  titre: string;
  texte: string;
  libelle: string;
  envoi: boolean;
  onAnnuler: () => void;
  onConfirmer: () => void;
}) {
  return (
    <Formulaire
      titre={titre}
      onSubmit={(e) => {
        e.preventDefault();
        if (!envoi) onConfirmer();
      }}
    >
      <p className="m-0 text-sm text-encre-douce">{texte}</p>
      <Boutons envoi={envoi} libelle={libelle} onAnnuler={onAnnuler} danger />
    </Formulaire>
  );
}

// ── Une échéance propre : l'ajout et la modification ────────────────────────

type ValeursEcheance = { title: string; due_on: string; notes: string };
type Erreurs = Partial<Record<"title" | "due_on", string>>;

function FormEcheance({
  titre,
  libelle,
  initial,
  onAnnuler,
  onEnvoyer,
  onEnregistre,
}: {
  titre: string;
  libelle: string;
  initial: ValeursEcheance;
  onAnnuler: () => void;
  onEnvoyer: (v: ValeursEcheance) => Promise<ReponseEcriture>;
  onEnregistre: (r: ReponseEcriture) => void;
}) {
  const id = useId();
  const [v, setV] = useState(initial);
  const [erreurs, setErreurs] = useState<Erreurs>({});
  const [general, setGeneral] = useState<string | null>(null);
  const [envoi, setEnvoi] = useState(false);
  const [alerte, signaler] = useAlerte();
  const cibler = useCibleApresRendu();
  const intitule = useRef<HTMLInputElement>(null);
  const date = useRef<HTMLInputElement>(null);
  // Le résumé des erreurs, dit même quand le focus ne bouge pas (Entrée dans
  // le champ déjà fautif) ; une espace insécable alterne pour qu'il se redise.
  const [resume, setResume] = useState({ texte: "", n: 0 });

  const refuser = (e2: Erreurs) => {
    setErreurs(e2);
    setResume((r) => ({ texte: [e2.title, e2.due_on].filter(Boolean).join(" "), n: r.n + 1 }));
    const ref: RefObject<HTMLInputElement | null> = e2.title ? intitule : date;
    cibler(() => ref.current);
  };

  const envoyer = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    const e2: Erreurs = {};
    if (!v.title.trim()) e2.title = "Indique l'intitulé de l'échéance.";
    if (!v.due_on) e2.due_on = "Indique la date de l'échéance.";
    if (e2.title || e2.due_on) return refuser(e2);
    setErreurs({});
    setResume((r) => ({ texte: "", n: r.n }));
    setGeneral(null);
    setEnvoi(true);
    try {
      onEnregistre(await onEnvoyer({ ...v, title: v.title.trim() }));
    } catch (err) {
      const r = refusDe(err);
      const champs = r.champs ?? {};
      if (champs.title?.length || champs.due_on?.length) {
        refuser({ title: champs.title?.[0] && `Intitulé : ${champs.title[0]}.`, due_on: champs.due_on?.[0] && `Échéance : ${champs.due_on[0]}.` });
      } else {
        setGeneral(messageRefus(r, "L'échéance n'a pas pu être enregistrée. Réessaie."));
        signaler();
      }
      setEnvoi(false);
    }
  };

  const aide = (cle: keyof Erreurs) =>
    erreurs[cle] ? (
      <span id={`${id}-${cle}`} className="font-normal text-alerte">
        {erreurs[cle]}
      </span>
    ) : null;

  return (
    <Formulaire titre={titre} onSubmit={envoyer}>
      <p aria-live="assertive" className="sr-only" data-testid="annonce-refus">
        {resume.texte ? `${resume.texte}${resume.n % 2 ? " " : ""}` : ""}
      </p>
      <label className={etiquette}>
        Intitulé
        <input
          ref={intitule}
          value={v.title}
          onChange={(e) => setV({ ...v, title: e.target.value })}
          placeholder="Ex. : déposer les statuts modifiés au greffe"
          aria-invalid={!!erreurs.title || undefined}
          aria-describedby={erreurs.title ? `${id}-title` : undefined}
          className={champ}
        />
      </label>
      {aide("title")}
      <label className={etiquette}>
        Échéance
        <input
          ref={date}
          type="date"
          value={v.due_on}
          onChange={(e) => setV({ ...v, due_on: e.target.value })}
          aria-invalid={!!erreurs.due_on || undefined}
          aria-describedby={erreurs.due_on ? `${id}-due_on` : undefined}
          className={champ}
        />
      </label>
      {aide("due_on")}
      <label className={etiquette}>
        Note
        <input value={v.notes} onChange={(e) => setV({ ...v, notes: e.target.value })} className={champ} />
      </label>
      {general && (
        <p ref={alerte} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {general}
        </p>
      )}
      <Boutons envoi={envoi} libelle={libelle} onAnnuler={onAnnuler} />
    </Formulaire>
  );
}

function FormNouvelle({
  structure,
  annee,
  onFermer,
  onAjoutee,
}: {
  structure: Structure;
  annee: number;
  onFermer: () => void;
  onAjoutee: (r: ReponseEcriture) => void;
}) {
  const titre = useTitreFiche();
  return (
    <div className="flex flex-col gap-4 p-6" data-testid="fiche-nouvelle">
      <div className="flex items-start justify-between gap-3">
        <div className="flex min-w-0 flex-col gap-1">
          <p className="m-0 text-sm text-texte-discret">
            {structure.nom} · exercice {annee}
          </p>
          <h2 id="nouvelle-titre" ref={titre} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
            Ajouter une échéance
          </h2>
        </div>
        <Fermer onFermer={onFermer} />
      </div>
      <p className="m-0 text-sm text-encre-douce">
        Une échéance propre à la structure (statuts modifiés, rapport d'agrément…), avec sa date. Elle commence à faire.
      </p>
      <FormEcheance
        titre="L'échéance"
        libelle="Ajouter"
        initial={{ title: "", due_on: "", notes: "" }}
        onAnnuler={onFermer}
        onEnvoyer={(v) => ajouterEcheance(structure.id, annee, v)}
        onEnregistre={onAjoutee}
      />
    </div>
  );
}
