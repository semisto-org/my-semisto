import { useEffect, useId, useState, type FormEvent } from "react";
import type { ChampsPack, Pack, PagePrix } from "../../api/academyPrix";
import { euros } from "./EnteteSession";
import { aide, Bloc, bouton, Champ, champ, danger, discret, ERREUR_MONTANT, etiquette, Fait, focus, lireNombre, principal, Refus, secondaire, verifier, versChamp, type Agir, type Erreurs } from "./PrixCommun";

// Les packs d'inscription d'une session, d'après la section « Packs » de l'écran
// v1 `trainings#edit` (`participant_lists/training_packs/_pack`) : un lot de
// tarifs vendu à prix groupé, au choix de la personne qui s'inscrit. L'état
// d'abord (prix, acompte, économie, composition, ventes, sélections), l'édition
// derrière « Modifier le pack ».

// Ce que la v1 dit après chaque geste (`flash.training_packs`, `flash.registration_packs`).
const CREE = "Pack d'inscription créé.";
const A_JOUR = "Pack d'inscription mis à jour.";
const SUPPRIME = "Pack d'inscription supprimé.";
const SELECTION_AJOUTEE = "Pack ajouté au participant.";
const SELECTION_RETIREE = "Sélection de pack retirée.";

const ERREUR_NOM = "Indique le nom du pack.";
const ERREUR_PERSONNES = "Indique un nombre entier de personnes, au moins 1.";
const ERREUR_QUANTITE = "Indique un nombre entier, 0 pour ne pas inclure ce tarif.";

const personnes = (n: number) => (n > 1 ? `${n} personnes` : `${n} personne`);
const selections = (n: number) => (n === 0 ? "Aucune sélection" : n === 1 ? "1 sélection" : `${n} sélections`);

type Echos = (cle: string) => { refus: string | null; ok: string };

// Pose le focus sur l'élément `id` au rendu suivant (une question qui apparaît,
// un bouton qui revient).
const focaliser = (id: string) => requestAnimationFrame(() => document.getElementById(id)?.focus());

export function BlocPacks({ page, occupe, agir, echos }: { page: PagePrix; occupe: boolean; agir: Agir; echos: Echos }) {
  const [ouvert, setOuvert] = useState(false);
  const creation = echos("pack-nouveau");
  const bloc = echos("packs");
  return (
    <Bloc
      id="prix-packs"
      titre="Packs d'inscription"
      enTete={
        <button id="pack-nouveau-bouton" type="button" aria-expanded={ouvert} aria-controls="pack-nouveau" onClick={() => setOuvert((o) => !o)} className={principal}>
          Nouveau pack
        </button>
      }
    >
      <Fait message={creation.ok || bloc.ok} />
      <Refus message={bloc.refus} />
      {ouvert && (
        <div id="pack-nouveau" className="rounded-xl border border-encre/10 p-3">
          <FormPack
            page={page}
            occupe={occupe}
            libelleBouton="Créer le pack"
            refus={creation.refus}
            onEnvoyer={(champs) => agir({ geste: "pack", champs }, CREE, "pack-nouveau", "pack-nouveau-bouton", () => setOuvert(false))}
            onAnnuler={() => {
              setOuvert(false);
              focaliser("pack-nouveau-bouton");
            }}
          />
        </div>
      )}
      {page.packs.length === 0 ? (
        <p className="m-0 rounded-xl border border-dashed border-encre/20 px-4 py-6 text-center text-sm text-texte-discret">Aucun pack sur cette formation.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-4 p-0">
          {page.packs.map((p) => (
            <CartePack key={p.id} pack={p} page={page} occupe={occupe} agir={agir} echos={echos(`pack-${p.id}`)} />
          ))}
        </ul>
      )}
    </Bloc>
  );
}

// Créer ou corriger un pack. Avec un seul tarif, la composition se dit en
// personnes (un Duo = 2) ; avec plusieurs, une quantité par tarif ; sans tarif,
// pas de composition (comme la v1).
function FormPack({
  page,
  pack,
  occupe,
  libelleBouton,
  refus,
  onEnvoyer,
  onAnnuler,
}: {
  page: PagePrix;
  pack?: Pack;
  occupe: boolean;
  libelleBouton: string;
  refus: string | null;
  onEnvoyer: (champs: ChampsPack) => void;
  onAnnuler: () => void;
}) {
  const ids = useId();
  const tarifs = page.tarifs_pack;
  const quantiteInitiale = (categorie: number) => pack?.composition.find((c) => c.categorie_id === categorie)?.quantite ?? 0;
  const [nom, setNom] = useState(pack?.nom ?? "");
  const [prix, setPrix] = useState(versChamp(pack?.prix_cents ?? 0));
  const [acompte, setAcompte] = useState(versChamp(pack?.acompte_cents ?? 0));
  // Comme la v1 : à la création, le nombre de personnes au prix de base (2 par
  // défaut) ; à l'édition, en personnes avec un seul tarif, sinon par tarif.
  const premier = tarifs[0];
  const parPersonnes = tarifs.length === 1 || (!pack && tarifs.length > 0);
  const [quantites, setQuantites] = useState<Record<number, string>>(() =>
    Object.fromEntries(tarifs.map((t, i) => [t.categorie_id, String(pack ? quantiteInitiale(t.categorie_id) : i === 0 ? 2 : 0)])),
  );
  const [erreurs, setErreurs] = useState<Erreurs>({});
  const id = (nom: string) => `${ids}-${nom}`;
  const envoyes = parPersonnes ? tarifs.slice(0, 1) : tarifs;
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    const [p, a] = [lireNombre(prix), lireNombre(acompte)];
    const minimum = pack ? 0 : 1;
    const quantiteValide = (t: string) => /^\d+$/.test(t.trim()) && Number(t) >= minimum;
    const trouvees = verifier([
      [id("nom"), nom.trim() ? null : ERREUR_NOM],
      [id("prix"), p === null ? ERREUR_MONTANT : null],
      [id("acompte"), a === null ? ERREUR_MONTANT : null],
      ...envoyes.map((t): [string, string | null] => [
        id(`q-${t.categorie_id}`),
        quantiteValide(quantites[t.categorie_id] ?? "") ? null : parPersonnes && !pack ? ERREUR_PERSONNES : ERREUR_QUANTITE,
      ]),
    ]);
    setErreurs(trouvees);
    if (Object.keys(trouvees).length || p === null || a === null) return;
    const items = Object.fromEntries(envoyes.map((t) => [String(t.categorie_id), Number(quantites[t.categorie_id])]));
    onEnvoyer({ name: nom.trim(), price_euros: p, deposit_euros: a, ...(envoyes.length ? { items } : {}) });
  };
  const corriger = (cle: string, set: (v: string) => void) => (v: string) => {
    set(v);
    if (erreurs[cle]) setErreurs(({ [cle]: _, ...reste }) => reste);
  };
  const quantite = (categorie: number) => corriger(id(`q-${categorie}`), (v) => setQuantites((q) => ({ ...q, [categorie]: v })));
  return (
    <form onSubmit={envoyer} noValidate aria-label={pack ? `Modifier le pack ${pack.nom}` : "Nouveau pack"} className="grid gap-3 sm:grid-cols-[minmax(0,2fr)_repeat(3,minmax(0,1fr))]">
      <Champ id={id("nom")} libelle="Nom du pack" valeur={nom} onChange={corriger(id("nom"), setNom)} erreur={erreurs[id("nom")]} placeholder={pack ? undefined : "Pack famille"} />
      <Champ id={id("prix")} libelle="Prix groupé (€)" inputMode="decimal" valeur={prix} onChange={corriger(id("prix"), setPrix)} erreur={erreurs[id("prix")]} />
      <Champ id={id("acompte")} libelle="Acompte (€)" inputMode="decimal" valeur={acompte} onChange={corriger(id("acompte"), setAcompte)} erreur={erreurs[id("acompte")]} />
      {parPersonnes && premier && (
        <Champ
          id={id(`q-${premier.categorie_id}`)}
          libelle="Nombre de personnes"
          inputMode="numeric"
          valeur={quantites[premier.categorie_id] ?? ""}
          onChange={quantite(premier.categorie_id)}
          erreur={erreurs[id(`q-${premier.categorie_id}`)]}
        />
      )}
      {!parPersonnes && tarifs.length > 0 && (
        <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0 sm:col-span-4" aria-describedby={`${ids}-aide`}>
          <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">Tarifs inclus</legend>
          <div className="grid gap-3 sm:grid-cols-3">
            {tarifs.map((t) => (
              <Champ
                key={t.categorie_id}
                id={id(`q-${t.categorie_id}`)}
                libelle={`${t.libelle} · ${euros(t.prix_cents)}`}
                inputMode="numeric"
                valeur={quantites[t.categorie_id] ?? ""}
                onChange={quantite(t.categorie_id)}
                erreur={erreurs[id(`q-${t.categorie_id}`)]}
              />
            ))}
          </div>
          <p id={`${ids}-aide`} className={aide}>
            Quantité de chaque tarif comprise dans le pack (0 = non inclus).
          </p>
        </fieldset>
      )}
      {tarifs.length === 0 && pack && <p className={`${aide} sm:col-span-4`}>Fixe d'abord le prix de la formation pour composer un pack.</p>}
      <div className="flex flex-col gap-2 sm:col-span-4">
        <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
          <button type="submit" aria-disabled={occupe} className={principal}>
            {libelleBouton}
          </button>
          <button type="button" onClick={onAnnuler} className={`${bouton} text-encre-douce hover:bg-survol-liste`}>
            Annuler
          </button>
        </div>
        <Refus message={refus} />
      </div>
    </form>
  );
}

function CartePack({ pack, page, occupe, agir, echos }: { pack: Pack; page: PagePrix; occupe: boolean; agir: Agir; echos: { refus: string | null; ok: string } }) {
  const [edition, setEdition] = useState(false);
  const [confirme, setConfirme] = useState<"pack" | number | null>(null);
  const [participant, setParticipant] = useState("");
  const ids = useId();
  const cle = `pack-${pack.id}`;
  const titre = `pack-titre-${pack.id}`;
  const basculer = `pack-modifier-${pack.id}`;
  const supprimer = `pack-supprimer-${pack.id}`;
  const question = `${ids}-question`;
  useEffect(() => {
    if (confirme === null) return;
    const r = requestAnimationFrame(() => document.getElementById(question)?.focus());
    return () => cancelAnimationFrame(r);
  }, [confirme, question]);

  const composition =
    pack.composition.length === 0
      ? null
      : page.tarifs_pack.length === 1
        ? [personnes(pack.places), pack.au_lieu_de_cents > 0 ? `au lieu de ${euros(pack.au_lieu_de_cents)}` : null].filter(Boolean).join(" · ")
        : pack.composition.map((c) => `${c.quantite} × ${c.libelle}`).join(" · ");
  const ajouter = (e: FormEvent) => {
    e.preventDefault();
    if (occupe || !participant) return;
    agir({ geste: "selection", id: pack.id, participant_id: Number(participant) }, SELECTION_AJOUTEE, cle, titre, () => setParticipant(""));
  };
  const annulerConfirmation = () => {
    const retour = confirme === "pack" ? supprimer : `pack-${pack.id}-retirer-${confirme}`;
    setConfirme(null);
    focaliser(retour);
  };

  return (
    <li aria-labelledby={titre} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-loam-50/40 p-4">
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <h3 id={titre} tabIndex={-1} className="m-0 break-words text-lg font-bold text-encre outline-none">
          {pack.nom}
        </h3>
        <p className="m-0 flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-encre-douce">
          <span className="font-bold tabular-nums text-prune">{euros(pack.prix_cents)}</span>
          {pack.acompte_cents > 0 && <span className="tabular-nums">· acompte {euros(pack.acompte_cents)}</span>}
          {pack.economie_cents > 0 && (
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-prune">Économie de {euros(pack.economie_cents)}</span>
          )}
        </p>
      </div>
      {composition && <p className="m-0 text-sm text-encre-douce">{composition}</p>}

      <div className="flex flex-col gap-2 border-t border-encre/10 pt-3">
        <p className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">
          {selections(pack.ventes)} · <span className="tabular-nums">{euros(pack.recette_cents)}</span>
        </p>
        {pack.selections.length > 0 && (
          <ul aria-label={`Sélections du pack ${pack.nom}`} className="m-0 flex list-none flex-wrap gap-2 p-0">
            {pack.selections.map((s) => (
              <li key={s.id} className="inline-flex max-w-full items-center gap-1 rounded-full bg-white pl-3 text-sm text-encre ring-1 ring-inset ring-encre/10">
                <span className="min-w-0 break-words">{s.nom}</span>
                <button
                  id={`pack-${pack.id}-retirer-${s.id}`}
                  type="button"
                  aria-label={`Retirer la sélection de ${s.nom}`}
                  aria-disabled={occupe}
                  onClick={() => setConfirme(s.id)}
                  className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full text-texte-discret hover:bg-danger-50 hover:text-danger-700 ${focus}`}
                >
                  <span aria-hidden="true">×</span>
                </button>
              </li>
            ))}
          </ul>
        )}
        {page.participants.length > 0 && (
          <form onSubmit={ajouter} className="flex flex-wrap items-end gap-2">
            <label className={`${etiquette} w-full sm:w-auto sm:max-w-xs sm:flex-1`}>
              Participant
              <select value={participant} onChange={(e) => setParticipant(e.target.value)} className={champ}>
                <option value="">Choisir un participant…</option>
                {page.participants.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.nom}
                  </option>
                ))}
              </select>
            </label>
            <button type="submit" aria-disabled={occupe || !participant} className={secondaire}>
              Ajouter au participant
            </button>
          </form>
        )}
      </div>

      {confirme !== null && (
        <div className="flex flex-wrap items-center gap-3 rounded-lg bg-tuile-rose p-3">
          <p id={question} tabIndex={-1} className="m-0 min-w-0 text-sm font-semibold text-ton-erreur outline-none">
            {confirme === "pack" ? "Supprimer ce pack d'inscription ?" : "Retirer ce pack de ce participant ?"}
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={occupe}
              onClick={() =>
                confirme === "pack"
                  ? agir({ geste: "pack_supprimer", id: pack.id }, SUPPRIME, "packs", "prix-packs", () => setConfirme(null))
                  : agir({ geste: "selection_retirer", id: pack.id, selection: confirme }, SELECTION_RETIREE, cle, titre, () => setConfirme(null))
              }
              className={danger}
            >
              {confirme === "pack" ? "Supprimer" : "Retirer"}
            </button>
            <button type="button" onClick={annulerConfirmation} className={`${bouton} text-encre-douce hover:bg-survol-liste`}>
              Annuler
            </button>
          </div>
        </div>
      )}

      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <button id={basculer} type="button" aria-expanded={edition} aria-controls={`${ids}-edition`} onClick={() => setEdition((o) => !o)} className={secondaire}>
          Modifier le pack
        </button>
        {confirme !== "pack" && (
          <button id={supprimer} type="button" aria-disabled={occupe} onClick={() => setConfirme("pack")} className={discret}>
            Supprimer
          </button>
        )}
        <Fait message={echos.ok} />
      </div>
      <Refus message={echos.refus} />
      {edition && (
        <div id={`${ids}-edition`}>
          <FormPack
            page={page}
            pack={pack}
            occupe={occupe}
            libelleBouton="Enregistrer"
            refus={null}
            onEnvoyer={(champs) => agir({ geste: "pack_modifier", id: pack.id, champs }, A_JOUR, cle, basculer, () => setEdition(false))}
            onAnnuler={() => {
              setEdition(false);
              focaliser(basculer);
            }}
          />
        </div>
      )}
    </li>
  );
}
