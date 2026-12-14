import { useEffect, useId, useRef, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, messageRefus, refusDe, type Refus } from "../../api/administratif";
import { ajouterPeriode, supprimerPeriode, useBareme, type Bareme as DonneesBareme, type LigneBareme, type NouvellePeriode } from "../../api/administratifMembres";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { champ, etiquette, secondaire } from "./FormulaireDepense";
import { jour } from "./PiecesCommunes";

// v2 (A17) : le barème des cotisations (v1 `membership_fee_rates`), période
// par période et type par type. Lisible par la lentille ; ajouter une période
// (typiquement l'an prochain) et retirer une période pas encore commencée sont
// des gestes d'admin du hub. Une période commencée a pu servir à calculer des
// cotisations : elle ne se supprime pas. Un montant illisible est refusé,
// jamais enregistré à 0 €.

const periodes = (n: number) => (n === 0 ? "aucune période" : n === 1 ? "1 période" : `${n} périodes`);

export function Bareme() {
  const lentille = useLentilleAdministratif();
  const requete = useBareme(lentille === true);
  return (
    <CadreAdministratif
      titre="Barème des cotisations"
      ecran="members"
      lentille={lentille}
      requete={requete}
      sousTitre={(b) => `Montant de la cotisation par type d'adhésion · ${periodes(b.lignes.length)}`}
    >
      {(b) => <Contenu bareme={b} />}
    </CadreAdministratif>
  );
}

function Contenu({ bareme: b }: { bareme: DonneesBareme }) {
  const client = useQueryClient();
  const titreId = useId();
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  // `?nouvelle=1` (l'ancienne page « Nouvelle période ») ouvre le formulaire, pour un·e admin seulement : pour les
  // autres, la liste reste lisible sans formulaire.
  const [ouvert, setOuvert] = useState(() => params.get("nouvelle") === "1" && b.admin);
  // Le lien est pris à l'ouverture : il quitte l'adresse (remplacée), recharger la page ne rouvre pas le formulaire.
  useEffect(() => {
    if (!params.has("nouvelle")) return;
    const p = new URLSearchParams(params);
    p.delete("nouvelle");
    naviguer(`/administratif/membres/bareme${p.toString() ? `?${p}` : ""}`, { replace: true });
    // Une seule fois, à l'ouverture de la page.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  const [aSupprimer, setASupprimer] = useState<number | null>(null);
  const [envoi, setEnvoi] = useState(false);
  const [annonce, setAnnonce] = useState("");
  const [refus, setRefus] = useState<{ message: string; champ: string | null } | null>(null);
  const [nbRefus, setNbRefus] = useState(0);
  const alerte = useRef<HTMLParagraphElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const nouvelle = useRef<HTMLButtonElement>(null);
  const liste = useRef<HTMLUListElement>(null);
  // Où rendre le focus après un geste, une fois la liste relue.
  const [retour, setRetour] = useState<{ n: number; vers: "nouvelle" | { supprimer: number } | { rang: number; id: number } } | null>(null);
  const focusPose = useRef(0);
  useEffect(() => {
    if (!nbRefus) return;
    // Un champ fautif du formulaire reçoit le focus (l'alerte le décrit) ;
    // sinon, l'alerte elle-même.
    const fautif = refus?.champ && ouvert ? document.querySelector<HTMLElement>(`[data-champ="${refus.champ}"]`) : null;
    (fautif ?? alerte.current)?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [nbRefus]);
  useEffect(() => {
    if (!retour || focusPose.current === retour.n) return;
    const v = retour.vers;
    // La période retirée doit avoir quitté la liste relue avant d'y chercher sa voisine.
    if (typeof v === "object" && "rang" in v && b.lignes.some((l) => l.id === v.id)) return;
    focusPose.current = retour.n;
    if (v === "nouvelle") nouvelle.current?.focus();
    else if ("supprimer" in v) document.getElementById(`${titreId}-supprimer-${v.supprimer}`)?.focus();
    else {
      // La période retirée laisse sa place : le focus va à la ligne voisine.
      const items = liste.current?.querySelectorAll<HTMLElement>(":scope > li") ?? [];
      // Son bouton « Supprimer » s'il en a un (une période commencée n'en a
      // pas), sinon le titre de la liste.
      (items[Math.min(v.rang, items.length - 1)]?.querySelector<HTMLElement>("button") ?? titre.current)?.focus();
    }
  }, [retour, titreId, b.lignes]);
  const revenir = (vers: "nouvelle" | { supprimer: number } | { rang: number; id: number }) => setRetour((x) => ({ n: (x?.n ?? 0) + 1, vers }));

  const relire = () =>
    Promise.all([client.invalidateQueries({ queryKey: ["administratif", "bareme"] }), client.invalidateQueries({ queryKey: ["administratif", "membres"] })]);

  const echec = (r: Refus, defaut: string) => {
    setAnnonce("");
    const brut = r.code === "invalid_amount" ? "amount" : (r.field ?? Object.keys(r.champs ?? {})[0] ?? null);
    setRefus({ message: messageRefus(r, defaut), champ: brut === "amount_cents" ? "amount" : brut === "structure_id" ? "structure" : brut });
    setNbRefus((n) => n + 1);
  };

  const ajouter = async (p: NouvellePeriode) => {
    if (envoi) return;
    setEnvoi(true);
    setRefus(null);
    try {
      await ajouterPeriode(p);
      await relire();
      setOuvert(false);
      setAnnonce("Période tarifaire ajoutée.");
      revenir("nouvelle");
    } catch (e) {
      echec(refusDe(e), "La période n'a pas pu être ajoutée. Réessaie.");
    } finally {
      setEnvoi(false);
    }
  };

  const supprimer = async (l: LigneBareme, rang: number) => {
    if (envoi) return;
    setEnvoi(true);
    setRefus(null);
    try {
      await supprimerPeriode(l.id);
      await relire();
      setASupprimer(null);
      setAnnonce("Période tarifaire supprimée.");
      revenir({ rang, id: l.id });
    } catch (e) {
      echec(refusDe(e), "La période n'a pas pu être supprimée. Réessaie.");
    } finally {
      setEnvoi(false);
    }
  };

  const multi = b.options.structures.length > 1;
  return (
    <div className="flex min-w-0 flex-col gap-4">
      <div className="flex flex-wrap items-center gap-3">
        <Link to="/administratif/membres" className={`inline-flex min-h-11 items-center font-bold text-[var(--color-pole-heroes)] underline ${focus}`}>
          Retour aux membres
        </Link>
        {b.admin && (
          <button
            ref={nouvelle}
            type="button"
            aria-expanded={ouvert}
            onClick={() => {
              setRefus(null);
              setAnnonce("");
              if (ouvert) revenir("nouvelle");
              setOuvert((o) => !o);
            }}
            className={`${bouton} ml-auto bg-[var(--color-pole-heroes)] text-white`}
          >
            Nouvelle période tarifaire
          </button>
        )}
      </div>
      <p role="status" className="m-0 text-sm text-success-700 empty:hidden">
        {annonce}
      </p>
      {refus && (
        <p id={`${titreId}-erreur`} ref={alerte} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-ton-erreur focus:outline-none">
          {refus.message}
        </p>
      )}
      {ouvert && b.admin && (
        <FormPeriode
          bareme={b}
          envoi={envoi}
          erreur={refus ? { id: `${titreId}-erreur`, champ: refus.champ } : null}
          onAnnuler={() => {
            setOuvert(false);
            setRefus(null);
            revenir("nouvelle");
          }}
          onEnvoyer={(p) => void ajouter(p)}
        />
      )}

      <section aria-labelledby={titreId} className={`${carte} flex min-w-0 flex-col gap-2 p-5`}>
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
          Périodes tarifaires
        </h2>
        {b.lignes.length === 0 ? (
          <div data-testid="bareme-vide">
            <h3 className="m-0 text-lg font-black text-encre">Aucune période tarifaire</h3>
            <p className="mb-0 mt-1 text-encre-douce">Ajoute une première période pour fixer le montant des cotisations.</p>
          </div>
        ) : (
          <ul ref={liste} className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0" data-testid="periodes">
            {b.lignes.map((l, rang) => (
              <li key={l.id} className="flex min-w-0 flex-col gap-2 py-3" data-testid="periode">
                <div className="flex min-w-0 flex-wrap items-center gap-x-3 gap-y-1">
                  <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">{l.type.libelle}</span>
                  <span className="font-bold tabular-nums text-encre">{euros(l.montant_cents)} par an</span>
                  <span className="text-sm text-encre-douce">{l.au ? `du ${jour(l.du)} au ${jour(l.au)}` : `à partir du ${jour(l.du)}, sans échéance`}</span>
                  {multi && l.structure && <span className="text-sm text-texte-discret">{l.structure}</span>}
                  {l.commencee && <span className="text-xs text-texte-discret">Commencée : ne se supprime plus</span>}
                  {b.admin && !l.commencee && aSupprimer !== l.id && (
                    <button
                      id={`${titreId}-supprimer-${l.id}`}
                      type="button"
                      aria-label={`Supprimer la période ${l.type.libelle} du ${jour(l.du)}`}
                      onClick={() => (setRefus(null), setAnnonce(""), setASupprimer(l.id))}
                      className={`${secondaire} ml-auto`}
                    >
                      Supprimer
                    </button>
                  )}
                </div>
                {aSupprimer === l.id && (
                  <ConfirmerSuppression
                    nom={`la période ${l.type.libelle} du ${jour(l.du)}`}
                    envoi={envoi}
                    onConfirmer={() => void supprimer(l, rang)}
                    onAnnuler={() => {
                      setASupprimer(null);
                      revenir({ supprimer: l.id });
                    }}
                  />
                )}
              </li>
            ))}
          </ul>
        )}
      </section>
    </div>
  );
}

function ConfirmerSuppression({ nom, envoi, onConfirmer, onAnnuler }: { nom: string; envoi: boolean; onConfirmer: () => void; onAnnuler: () => void }) {
  const ref = useRef<HTMLButtonElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <div role="group" aria-label={`Supprimer ${nom}`} className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3">
      <p className="m-0 text-sm text-encre-douce">Supprimer cette période tarifaire ?</p>
      <div className="flex flex-wrap gap-2">
        <button ref={ref} type="button" aria-disabled={envoi || undefined} onClick={() => !envoi && onConfirmer()} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {envoi ? "Suppression…" : "Supprimer la période"}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </div>
  );
}

function FormPeriode({
  bareme: b,
  envoi,
  erreur,
  onAnnuler,
  onEnvoyer,
}: {
  bareme: DonneesBareme;
  envoi: boolean;
  erreur: { id: string; champ: string | null } | null;
  onAnnuler: () => void;
  onEnvoyer: (p: NouvellePeriode) => void;
}) {
  const [p, setP] = useState<NouvellePeriode>({
    membership_type: b.nouvelle.type,
    amount_euros: "",
    valid_from: b.nouvelle.du,
    valid_until: "",
    structure_id: b.options.structure_defaut ?? "",
  });
  const ref = useRef<HTMLFormElement>(null);
  const idAide = useId();
  useEffect(() => ref.current?.querySelector<HTMLElement>("select, input")?.focus(), []);
  const poser = (cle: keyof NouvellePeriode) => (e: { target: { value: string } }) => setP((x) => ({ ...x, [cle]: e.target.value }));
  // Le champ fautif porte l'erreur (et `data-champ`, par où le focus le trouve).
  const fautif = (champ: string) => ({
    "data-champ": champ,
    ...(erreur?.champ === champ ? { "aria-invalid": true as const, "aria-describedby": erreur.id } : {}),
  });
  const multi = b.options.structures.length > 1;
  return (
    <form
      ref={ref}
      noValidate
      aria-label="Nouvelle période tarifaire"
      onSubmit={(e) => {
        e.preventDefault();
        if (!envoi) onEnvoyer(p);
      }}
      className={`${carte} flex min-w-0 flex-col gap-3 p-5`}
    >
      <h2 className="m-0 text-base font-black text-encre">Nouvelle période tarifaire</h2>
      <div className="grid min-w-0 gap-3 sm:grid-cols-2">
        <label className={etiquette}>
          Type d'adhésion
          <select value={p.membership_type} onChange={poser("membership_type")} className={`${champ} border-filet-champ`} {...fautif("membership_type")}>
            {b.options.types.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
        {multi && (
          <label className={etiquette}>
            Structure
            <select value={p.structure_id} onChange={poser("structure_id")} className={`${champ} border-filet-champ`} {...fautif("structure")}>
              {b.options.structures.map((o) => (
                <option key={o.cle} value={o.cle}>
                  {o.libelle}
                </option>
              ))}
            </select>
          </label>
        )}
        <div className="flex min-w-0 flex-col gap-1">
          <label className={etiquette}>
            Montant (€ par an)
            <input
              type="text"
              inputMode="decimal"
              autoComplete="off"
              required
              value={p.amount_euros}
              onChange={poser("amount_euros")}
              className={`${champ} border-filet-champ tabular-nums`}
              {...fautif("amount")}
              aria-describedby={fautif("amount")["aria-describedby"] ? `${erreur!.id} ${idAide}` : idAide}
            />
          </label>
          <span id={idAide} className="text-xs text-texte-discret">
            Par exemple 20 ou 20,50.
          </span>
        </div>
        <label className={etiquette}>
          Valable du
          <input type="date" required value={p.valid_from} onChange={poser("valid_from")} className={`${champ} border-filet-champ`} {...fautif("valid_from")} />
        </label>
        <label className={etiquette}>
          Valable jusqu'au (facultatif)
          <input type="date" value={p.valid_until} onChange={poser("valid_until")} className={`${champ} border-filet-champ`} {...fautif("valid_until")} />
        </label>
      </div>
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {envoi ? "Enregistrement…" : "Ajouter la période"}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}
