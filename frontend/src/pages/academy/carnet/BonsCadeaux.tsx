import { useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { ApiError } from "../../../api/client";
import {
  useAnnulerBon,
  useAnnulerCommande,
  useBonsCadeaux,
  useEnregistrerRemise,
  useEnregistrerType,
  useEnvoyerBon,
  useFacturerCommande,
  useSupprimerType,
  type Bon,
  type BonsCadeaux as Donnees,
  type ChampsType,
  type Commande,
  type TypeDeBon,
} from "../../../api/academyGiftVouchers";
import { ConfirmationEnLigne } from "../../../ui/ConfirmationEnLigne";
import { ListeCherchable } from "../../../ui/ListeCherchable";
import { bouton, boutonCreer, CadreAcademy, carte, focus, useLentille } from "../CadreAcademy";

// Academy › Réglages › Bons-cadeaux (2026-12-09, Michael) : ce qu'on vend (les
// types de bon, une place à une activité d'un type d'activité, en simple ou en
// duo), le lien de la page publique d'achat à partager, et les bons vendus,
// leur état, à qui ils sont partis et combien de places ont servi. Un bon payé
// dont l'envoi est programmé peut partir tout de suite ; un bon sans place
// utilisée peut s'annuler.
//
// 2026-12-15 : l'offre entreprises. Le lien de la page de commande en nombre,
// le palier de remise sur quantité et les commandes : leur facture (émise
// d'office, relançable quand quelque chose la bloquait) et leur état. Les bons
// d'une commande partent ensemble à la personne de contact au paiement.

const champ = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const etiquette = "text-sm font-bold text-encre";

const euros = (cents: number) =>
  new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR", minimumFractionDigits: cents % 100 === 0 ? 0 : 2 }).format(cents / 100);
const jour = (iso: string | null) => (iso ? new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric" }).format(new Date(iso)) : "");
const moment = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }).format(new Date(iso));

const TEINTES: Record<string, string> = {
  pending: "bg-encre/7 text-encre-douce ring-encre/10",
  scheduled: "bg-tuile-lavande text-encre-douce ring-prune/20",
  valid: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  used: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  expired: "bg-encre/7 text-texte-discret ring-encre/10",
  cancelled: "bg-encre/7 text-texte-discret ring-encre/10",
};

const messageErreur = (e: unknown) => {
  if (e instanceof ApiError) {
    const erreur = (e.details as { error?: { messages?: string[] } }).error;
    if (erreur?.messages?.length) return erreur.messages.join(" ");
    if (e.code === "gift_voucher_kind_in_use") return "Ce type de bon a déjà été vendu : désactive-le plutôt que de le supprimer.";
    if (e.code === "gift_voucher_used") return "Une place de ce bon a déjà servi : il ne peut plus être annulé.";
    if (e.code === "gift_voucher_order_paid") return "Cette commande est payée et ses bons sont partis : elle ne peut plus être annulée.";
    if (e.code === "gift_voucher_order_cancelled") return "Cette commande est annulée.";
  }
  return "L'enregistrement a échoué. Réessaie.";
};

export function BonsCadeaux() {
  const lentille = useLentille();
  const requete = useBonsCadeaux(lentille === true);
  const [annonce, setAnnonce] = useState("");

  return (
    <CadreAcademy
      rubrique="Réglages"
      onglet="settings"
      sousOnglet="gift_vouchers"
      lentille={lentille}
      requete={requete}
      actions={(d) => (d.lien_public ? <LienPublic url={d.lien_public} annoncer={setAnnonce} /> : null)}
    >
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {annonce}
          </p>
          <Totaux d={d} />
          <Types d={d} annoncer={setAnnonce} />
          <Entreprises d={d} annoncer={setAnnonce} />
          <Vendus d={d} annoncer={setAnnonce} />
        </>
      )}
    </CadreAcademy>
  );
}

function LienPublic({ url, annoncer }: { url: string; annoncer: (t: string) => void }) {
  const copier = () => {
    void navigator.clipboard?.writeText(url).then(
      () => annoncer("Lien de la page d'achat copié."),
      () => annoncer(url),
    );
  };
  return (
    <span className="flex flex-wrap items-center gap-2">
      <a href={url} target="_blank" rel="noreferrer" className={`${bouton} bg-white text-encre ring-1 ring-inset ring-filet-champ`} data-testid="voir-page-achat">
        Voir la page d'achat
      </a>
      <button type="button" onClick={copier} className={`${bouton} bg-encre text-white`} data-testid="copier-lien">
        Copier le lien
      </button>
    </span>
  );
}

function Totaux({ d }: { d: Donnees }) {
  const t = d.totaux;
  const cases = [
    { libelle: "Bons vendus", valeur: String(t.vendus) },
    { libelle: "Encaissé", valeur: euros(t.montant_cents) },
    { libelle: "Places offertes", valeur: String(t.places) },
    { libelle: "Places utilisées", valeur: String(t.places_utilisees) },
  ];
  return (
    <dl className="m-0 grid grid-cols-2 gap-3 sm:grid-cols-4" data-testid="totaux">
      {cases.map((c) => (
        <div key={c.libelle} className={`${carte} px-5 py-4`}>
          <dt className="text-sm text-texte-discret">{c.libelle}</dt>
          <dd className="m-0 mt-1 text-2xl font-black tabular-nums text-encre">{c.valeur}</dd>
        </div>
      ))}
    </dl>
  );
}

// ── Les types de bon ────────────────────────────────────────────────────────

function Types({ d, annoncer }: { d: Donnees; annoncer: (t: string) => void }) {
  const [edition, setEdition] = useState<number | "nouveau" | null>(null);
  const ouvreur = useRef<HTMLButtonElement | null>(null);
  const fermer = () => {
    setEdition(null);
    ouvreur.current?.focus();
  };

  return (
    <section aria-labelledby="bons-en-vente" className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 id="bons-en-vente" className="m-0 text-lg font-bold text-encre">
          Les bons en vente
        </h2>
        {edition !== "nouveau" && (
          <button
            type="button"
            className={boutonCreer}
            data-testid="nouveau-type"
            onClick={(e) => {
              ouvreur.current = e.currentTarget;
              setEdition("nouveau");
            }}
          >
            Nouveau type de bon
          </button>
        )}
      </div>
      {edition === "nouveau" && <FormulaireType d={d} onFini={(t) => { annoncer(t); fermer(); }} onAnnuler={fermer} />}
      {d.types.length === 0 && edition !== "nouveau" ? (
        <p className="m-0 rounded-xl border border-dashed border-filet-champ px-4 py-6 text-center text-encre-douce" data-testid="types-vide">
          Aucun bon en vente. Crée un type de bon, par exemple une place à une Semisto Experience au choix.
        </p>
      ) : (
        <ul className={`${carte} m-0 list-none divide-y divide-encre/5 overflow-hidden p-0`} data-testid="types">
          {d.types.map((t) =>
            edition === t.id ? (
              <li key={t.id} className="p-5">
                <FormulaireType d={d} type={t} onFini={(texte) => { annoncer(texte); fermer(); }} onAnnuler={fermer} />
              </li>
            ) : (
              <LigneType key={t.id} t={t} annoncer={annoncer} onModifier={(el) => { ouvreur.current = el; setEdition(t.id); }} />
            ),
          )}
        </ul>
      )}
    </section>
  );
}

function LigneType({ t, annoncer, onModifier }: { t: TypeDeBon; annoncer: (t: string) => void; onModifier: (el: HTMLButtonElement) => void }) {
  const supprimer = useSupprimerType();
  const [confirme, setConfirme] = useState(false);
  const [erreur, setErreur] = useState("");
  const bouton2 = useRef<HTMLButtonElement>(null);
  return (
    <li className="flex flex-wrap items-center gap-x-4 gap-y-2 px-5 py-3.5" data-testid="type">
      <span className="min-w-0 flex-1 basis-60">
        <span className="flex flex-wrap items-center gap-2">
          <span className={`font-bold ${t.actif ? "text-encre" : "text-texte-discret"}`}>{t.nom}</span>
          {t.duo && <span className="rounded-full bg-tuile-pousse px-2 py-0.5 text-xs font-semibold text-ton-succes ring-1 ring-inset ring-ton-succes/20">Duo possible</span>}
          {!t.actif && <span className="rounded-full bg-encre/7 px-2 py-0.5 text-xs font-semibold text-encre-douce ring-1 ring-inset ring-encre/10">Pas en vente</span>}
        </span>
        <span className="mt-0.5 block text-sm text-encre-douce">
          Valable pour toute activité « {t.type_activite} » · TVA {t.taux_tva} %
        </span>
      </span>
      <span className="text-lg font-black tabular-nums text-encre">
        {euros(t.prix_cents)} <span className="text-sm font-normal text-texte-discret">la place</span>
        {t.duo && t.prix_duo_cents != null && (
          <span className="block text-right text-sm font-semibold text-ton-succes">
            {euros(t.prix_duo_cents)} <span className="font-normal text-texte-discret">le duo</span>
          </span>
        )}
      </span>
      <span className="flex items-center gap-2">
        <button type="button" className={`${bouton} bg-white text-encre ring-1 ring-inset ring-filet-champ`} onClick={(e) => onModifier(e.currentTarget)}>
          Modifier <span className="sr-only">{t.nom}</span>
        </button>
        <button ref={bouton2} type="button" className={`${bouton} text-alerte`} onClick={() => setConfirme(true)}>
          Supprimer <span className="sr-only">{t.nom}</span>
        </button>
      </span>
      {confirme && (
        <div className="basis-full">
          <ConfirmationEnLigne
            texte={`Supprimer le bon « ${t.nom} » ?`}
            libelle="Supprimer"
            danger
            envoi={supprimer.isPending}
            onConfirmer={() =>
              supprimer.mutate(t.id, {
                onSuccess: () => annoncer(`Bon « ${t.nom} » supprimé.`),
                onError: (e) => {
                  setErreur(messageErreur(e));
                  setConfirme(false);
                },
              })
            }
            onAnnuler={() => {
              setConfirme(false);
              bouton2.current?.focus();
            }}
          />
        </div>
      )}
      {erreur && (
        <p role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </li>
  );
}

function FormulaireType({ d, type, onFini, onAnnuler }: { d: Donnees; type?: TypeDeBon; onFini: (t: string) => void; onAnnuler: () => void }) {
  const enregistrer = useEnregistrerType();
  const [champs, setChamps] = useState<ChampsType>({
    name: type?.nom ?? "",
    description: type?.description ?? "",
    training_type_id: type ? String(type.type_activite_id) : "",
    price_euros: type ? String(type.prix_cents / 100).replace(".", ",") : "",
    duo_price_euros: type?.prix_duo_cents != null ? String(type.prix_duo_cents / 100).replace(".", ",") : "",
    vat_rate: type?.taux_tva ?? (d.taux_tva.includes("21") ? "21" : (d.taux_tva[0] ?? "")),
    duo: type?.duo ?? true,
    active: type?.actif ?? true,
  });
  const [erreur, setErreur] = useState("");
  const pose = <K extends keyof ChampsType>(cle: K, valeur: ChampsType[K]) => setChamps((c) => ({ ...c, [cle]: valeur }));

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    setErreur("");
    if (!champs.training_type_id) {
      setErreur("Choisis le type d'activité pour lequel le bon vaut une place.");
      return;
    }
    enregistrer.mutate(
      {
        id: type?.id,
        champs: { ...champs, price_euros: champs.price_euros.replace(",", "."), duo_price_euros: champs.duo ? champs.duo_price_euros.replace(",", ".") : "" },
      },
      {
        onSuccess: () => onFini(type ? `Bon « ${champs.name} » enregistré.` : `Bon « ${champs.name} » créé.`),
        onError: (er) => setErreur(messageErreur(er)),
      },
    );
  };

  const options = [{ valeur: "", libelle: "Choisir un type d'activité" }, ...d.types_activite.map((t) => ({ valeur: String(t.id), libelle: t.nom }))];

  return (
    <form onSubmit={envoyer} className={type ? "flex flex-col gap-4" : `${carte} flex flex-col gap-4 p-5`} data-testid="formulaire-type" aria-label={type ? `Modifier le bon ${type.nom}` : "Nouveau type de bon"}>
      <div className="grid gap-4 sm:grid-cols-2">
        <label className="flex flex-col gap-1">
          <span className={etiquette}>Nom du bon</span>
          <input className={champ} required maxLength={120} value={champs.name} onChange={(e) => pose("name", e.target.value)} placeholder="Semisto Experience" />
        </label>
        <div className="flex flex-col gap-1">
          <ListeCherchable
            etiquette="Valable pour le type d'activité"
            etiquetteVisible={etiquette}
            options={options}
            valeur={champs.training_type_id}
            onChoisir={(v) => pose("training_type_id", v)}
            testId="choix-type-activite"
          />
        </div>
        <label className="flex flex-col gap-1">
          <span className={etiquette}>Prix d'une place, TVA comprise (€)</span>
          <input className={champ} required inputMode="decimal" value={champs.price_euros} onChange={(e) => pose("price_euros", e.target.value)} placeholder="50" />
        </label>
        <label className="flex flex-col gap-1">
          <span className={etiquette}>TVA de la vente (%)</span>
          <select className={champ} value={champs.vat_rate} onChange={(e) => pose("vat_rate", e.target.value)}>
            {d.taux_tva.map((t) => (
              <option key={t} value={t}>
                {t}
              </option>
            ))}
          </select>
        </label>
      </div>
      <label className="flex flex-col gap-1">
        <span className={etiquette}>Description sur la page d'achat</span>
        <textarea className={`${champ} min-h-20 py-2`} maxLength={600} value={champs.description} onChange={(e) => pose("description", e.target.value)} placeholder="Une journée au choix dans notre jardin-forêt à Naninne (Namur)." />
      </label>
      <div className="flex flex-wrap gap-x-6 gap-y-2">
        <label className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
          <input type="checkbox" className="h-5 w-5" checked={champs.duo} onChange={(e) => pose("duo", e.target.checked)} />
          Proposer aussi le duo (deux places)
        </label>
        {champs.duo && (
          <label className="flex flex-col gap-1">
            <span className={etiquette}>Prix du duo, deux places, TVA comprise (€)</span>
            <input className={`${champ} w-40`} required inputMode="decimal" value={champs.duo_price_euros} onChange={(e) => pose("duo_price_euros", e.target.value)} placeholder="90" data-testid="prix-duo" />
          </label>
        )}
        <label className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
          <input type="checkbox" className="h-5 w-5" checked={champs.active} onChange={(e) => pose("active", e.target.checked)} />
          En vente sur la page d'achat
        </label>
      </div>
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap justify-end gap-2">
        <button type="button" onClick={onAnnuler} className={`${bouton} text-encre`}>
          Annuler
        </button>
        <button type="submit" aria-disabled={enregistrer.isPending} className={`${bouton} bg-encre text-white`}>
          {type ? "Enregistrer" : "Créer le bon"}
        </button>
      </div>
    </form>
  );
}

// ── L'offre entreprises ─────────────────────────────────────────────────────

const TEINTES_COMMANDE: Record<string, string> = {
  ordered: "bg-tuile-lavande text-encre-douce ring-prune/20",
  invoiced: "bg-tuile-lavande text-encre-douce ring-prune/20",
  paid: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  cancelled: "bg-encre/7 text-texte-discret ring-encre/10",
};

function Entreprises({ d, annoncer }: { d: Donnees; annoncer: (t: string) => void }) {
  const copier = () => {
    if (!d.lien_entreprises) return;
    const url = d.lien_entreprises;
    void navigator.clipboard?.writeText(url).then(
      () => annoncer("Lien de la page entreprises copié."),
      () => annoncer(url),
    );
  };
  return (
    <section aria-labelledby="offre-entreprises" className="flex flex-col gap-3" data-testid="entreprises">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 id="offre-entreprises" className="m-0 text-lg font-bold text-encre">
          L'offre entreprises
        </h2>
        {d.lien_entreprises && (
          <span className="flex flex-wrap items-center gap-2">
            <a href={d.lien_entreprises} target="_blank" rel="noreferrer" className={`${bouton} bg-white text-encre ring-1 ring-inset ring-filet-champ`} data-testid="voir-page-entreprises">
              Voir la page entreprises
            </a>
            <button type="button" onClick={copier} className={`${bouton} bg-encre text-white`} data-testid="copier-lien-entreprises">
              Copier le lien
            </button>
          </span>
        )}
      </div>
      <p className="m-0 text-encre-douce">
        Une entreprise commande des bons en nombre. La facture part tout de suite, et les bons partent ensemble à sa personne de contact dès que la facture est payée.
      </p>
      <FormulaireRemise d={d} annoncer={annoncer} />
      {d.commandes.length === 0 ? (
        <p className="m-0 rounded-xl border border-dashed border-filet-champ px-4 py-6 text-center text-encre-douce" data-testid="commandes-vide">
          Aucune commande d'entreprise pour l'instant.
        </p>
      ) : (
        <div className={`${carte} overflow-x-auto`}>
          <table className="w-full min-w-[56rem] border-collapse text-left text-sm" data-testid="commandes">
            <thead className="text-xs uppercase tracking-wide text-texte-discret">
              <tr className="border-b border-encre/10">
                <th scope="col" className="px-4 py-3 font-semibold">Commandée le</th>
                <th scope="col" className="px-4 py-3 font-semibold">Entreprise</th>
                <th scope="col" className="px-4 py-3 font-semibold">Bons</th>
                <th scope="col" className="px-4 py-3 text-right font-semibold">Montant</th>
                <th scope="col" className="px-4 py-3 font-semibold">Facture</th>
                <th scope="col" className="px-4 py-3 font-semibold">État</th>
                <th scope="col" className="px-4 py-3"><span className="sr-only">Gestes</span></th>
              </tr>
            </thead>
            <tbody className="divide-y divide-encre/5">
              {d.commandes.map((c) => (
                <LigneCommande key={c.id} c={c} annoncer={annoncer} />
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

function FormulaireRemise({ d, annoncer }: { d: Donnees; annoncer: (t: string) => void }) {
  const enregistrer = useEnregistrerRemise();
  const [seuil, setSeuil] = useState(d.remise.seuil != null ? String(d.remise.seuil) : "");
  const [pourcentage, setPourcentage] = useState(String(d.remise.pourcentage || ""));
  const [erreur, setErreur] = useState("");
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    setErreur("");
    enregistrer.mutate(
      { discount_threshold: seuil.trim(), discount_percent: pourcentage.trim() || "0" },
      {
        onSuccess: () =>
          annoncer(seuil.trim() && Number(pourcentage) > 0 ? `Remise de ${pourcentage} % dès ${seuil} bons enregistrée.` : "Plus de remise sur quantité."),
        onError: (er) => setErreur(messageErreur(er)),
      },
    );
  };
  return (
    <form onSubmit={envoyer} className={`${carte} flex flex-wrap items-end gap-4 p-5`} data-testid="formulaire-remise" aria-label="Remise sur quantité">
      <span className="basis-full text-sm font-bold text-encre">Remise sur quantité</span>
      <label className="flex flex-col gap-1">
        <span className={etiquette}>Dès (bons)</span>
        <input className={`${champ} w-28`} inputMode="numeric" value={seuil} onChange={(e) => setSeuil(e.target.value)} placeholder="10" data-testid="remise-seuil" />
      </label>
      <label className="flex flex-col gap-1">
        <span className={etiquette}>Remise (%)</span>
        <input className={`${champ} w-28`} inputMode="numeric" value={pourcentage} onChange={(e) => setPourcentage(e.target.value)} placeholder="10" data-testid="remise-pourcentage" />
      </label>
      <button type="submit" aria-disabled={enregistrer.isPending} className={`${bouton} bg-encre text-white`}>
        Enregistrer
      </button>
      <span className="text-sm text-texte-discret">Laisse « Dès » vide pour ne pas faire de remise. La remise est figée sur chaque commande.</span>
      {erreur && (
        <p role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </form>
  );
}

function LigneCommande({ c, annoncer }: { c: Commande; annoncer: (t: string) => void }) {
  const facturer = useFacturerCommande();
  const annuler = useAnnulerCommande();
  const [confirme, setConfirme] = useState(false);
  const [erreur, setErreur] = useState("");
  const gesteAnnuler = useRef<HTMLButtonElement>(null);
  const ouverte = c.etat === "ordered" || c.etat === "invoiced";
  const aEmettre = c.etat === "ordered" || (c.etat === "invoiced" && c.facture && !c.facture.envoyee);

  return (
    <tr className="align-top" data-testid="commande">
      <td className="whitespace-nowrap px-4 py-3 tabular-nums text-encre-douce">{jour(c.commandee_le)}</td>
      <td className="px-4 py-3">
        <span className="flex items-center gap-2">
          {c.logo && <img src={c.logo} alt="" className="h-6 max-w-16 object-contain" />}
          <span className="font-bold text-encre">{c.entreprise}</span>
        </span>
        <span className="block text-xs text-texte-discret">{c.contact}</span>
        <span className="block break-all text-xs text-texte-discret">{c.contact_email}</span>
      </td>
      <td className="px-4 py-3">
        {c.lignes.map((l) => (
          <span key={`${l.type}-${l.places}`} className="block text-encre">
            {l.quantite} × {l.type}
            {l.places === 2 ? " (duo)" : ""}
          </span>
        ))}
      </td>
      <td className="whitespace-nowrap px-4 py-3 text-right tabular-nums text-encre">
        {euros(c.montant_cents)}
        {c.remise_pourcentage > 0 && <span className="block text-xs text-ton-succes">remise {c.remise_pourcentage} %</span>}
      </td>
      <td className="px-4 py-3">
        {c.facture?.numero ? (
          <Link to={`/administration/invoices?record=${c.facture.id}`} className="font-semibold text-encre underline">
            Facture {c.facture.numero}
          </Link>
        ) : (
          <span className="text-encre-douce">{c.facture ? "Brouillon" : "Pas encore émise"}</span>
        )}
        {c.facture?.numero && !c.facture.envoyee && <span className="block text-xs text-texte-discret">pas encore envoyée</span>}
        {c.erreur_facture && (
          <span className="mt-1 block max-w-64 text-xs font-semibold text-alerte" data-testid="erreur-facture">
            {c.erreur_facture}
          </span>
        )}
      </td>
      <td className="px-4 py-3">
        <span className={`inline-block whitespace-nowrap rounded-full px-2 py-0.5 text-xs font-semibold ring-1 ring-inset ${TEINTES_COMMANDE[c.etat] ?? TEINTES_COMMANDE.ordered}`} data-testid="commande-etat">
          {c.etat_libelle}
        </span>
        {c.payee_le && <span className="mt-1 block text-xs text-texte-discret">le {jour(c.payee_le)}</span>}
      </td>
      <td className="px-4 py-3 text-right">
        <span className="flex flex-col items-end gap-1">
          <a href={c.lien_suivi} target="_blank" rel="noreferrer" className={`${bouton} min-h-9 bg-white px-3 text-sm text-encre ring-1 ring-inset ring-filet-champ`}>
            Page de suivi
          </a>
          {aEmettre && (
            <button
              type="button"
              className={`${bouton} min-h-9 bg-white px-3 text-sm text-encre ring-1 ring-inset ring-filet-champ`}
              aria-disabled={facturer.isPending}
              onClick={() =>
                facturer.mutate(c.id, {
                  onSuccess: () => annoncer(`Facture de ${c.entreprise} relancée.`),
                  onError: (e) => setErreur(messageErreur(e)),
                })
              }
              data-testid="emettre-facture"
            >
              {c.etat === "ordered" ? "Émettre la facture" : "Envoyer la facture"}
            </button>
          )}
          {ouverte && !confirme && (
            <button ref={gesteAnnuler} type="button" className={`${bouton} min-h-9 px-3 text-sm text-alerte`} onClick={() => setConfirme(true)}>
              Annuler la commande
            </button>
          )}
          {confirme && (
            <ConfirmationEnLigne
              texte={`Annuler la commande de ${c.entreprise} ? Ses bons sont annulés. Une facture déjà émise se crédite dans Administratif.`}
              libelle="Annuler la commande"
              libelleRetour="Garder"
              danger
              envoi={annuler.isPending}
              onConfirmer={() =>
                annuler.mutate(c.id, {
                  onSuccess: () => annoncer(`Commande de ${c.entreprise} annulée.`),
                  onError: (e) => setErreur(messageErreur(e)),
                  onSettled: () => setConfirme(false),
                })
              }
              onAnnuler={() => {
                setConfirme(false);
                gesteAnnuler.current?.focus();
              }}
            />
          )}
          {erreur && (
            <span role="alert" className="text-xs font-bold text-alerte">
              {erreur}
            </span>
          )}
        </span>
      </td>
    </tr>
  );
}

// ── Les bons vendus ─────────────────────────────────────────────────────────

function Vendus({ d, annoncer }: { d: Donnees; annoncer: (t: string) => void }) {
  return (
    <section aria-labelledby="bons-vendus" className="flex flex-col gap-3">
      <h2 id="bons-vendus" className="m-0 text-lg font-bold text-encre">
        Les bons vendus
      </h2>
      {d.bons.length === 0 ? (
        <p className="m-0 rounded-xl border border-dashed border-filet-champ px-4 py-6 text-center text-encre-douce" data-testid="bons-vide">
          Aucun bon vendu pour l'instant. Partage le lien de la page d'achat sur le site, la newsletter ou les réseaux.
        </p>
      ) : (
        <div className={`${carte} overflow-x-auto`}>
          <table className="w-full min-w-[56rem] border-collapse text-left text-sm" data-testid="bons">
            <thead className="text-xs uppercase tracking-wide text-texte-discret">
              <tr className="border-b border-encre/10">
                <th scope="col" className="px-4 py-3 font-semibold">Acheté le</th>
                <th scope="col" className="px-4 py-3 font-semibold">Bon</th>
                <th scope="col" className="px-4 py-3 font-semibold">Offert par</th>
                <th scope="col" className="px-4 py-3 font-semibold">Pour</th>
                <th scope="col" className="px-4 py-3 text-right font-semibold">Places</th>
                <th scope="col" className="px-4 py-3 text-right font-semibold">Montant</th>
                <th scope="col" className="px-4 py-3 font-semibold">État</th>
                <th scope="col" className="px-4 py-3"><span className="sr-only">Gestes</span></th>
              </tr>
            </thead>
            <tbody className="divide-y divide-encre/5">
              {d.bons.map((b) => (
                <LigneBon key={b.id} b={b} annoncer={annoncer} />
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

function LigneBon({ b, annoncer }: { b: Bon; annoncer: (t: string) => void }) {
  const envoyer = useEnvoyerBon();
  const annuler = useAnnulerBon();
  const [confirme, setConfirme] = useState(false);
  const [erreur, setErreur] = useState("");
  const gesteAnnuler = useRef<HTMLButtonElement>(null);
  // Un bon d'entreprise en attente s'annule avec sa commande, pas seul.
  const annulable = (b.etat === "pending" || b.etat === "scheduled" || b.etat === "valid") && b.places_utilisees === 0 && !(b.commande_id && b.etat === "pending");

  const detailEtat =
    b.etat === "scheduled" && b.envoi_le
      ? `part le ${moment(b.envoi_le)}`
      : b.etat === "valid" && b.expire_le
        ? `jusqu'au ${jour(b.expire_le)}`
        : b.etat === "expired" && b.expire_le
          ? `le ${jour(b.expire_le)}`
          : null;

  return (
    <tr className="align-top" data-testid="bon">
      <td className="whitespace-nowrap px-4 py-3 tabular-nums text-encre-douce">{jour(b.achete_le)}</td>
      <td className="px-4 py-3">
        <span className="block font-bold text-encre">{b.type}</span>
        <span className="block font-mono text-xs tracking-wide text-texte-discret">{b.code}</span>
      </td>
      <td className="px-4 py-3">
        <span className="block text-encre">{b.acheteur}</span>
        <span className="block break-all text-xs text-texte-discret">{b.acheteur_email}</span>
      </td>
      <td className="px-4 py-3">
        <span className="block text-encre">{b.commande_id ? "À compléter" : b.beneficiaire}</span>
        <span className="block break-all text-xs text-texte-discret">
          {b.commande_id ? "Commande entreprise" : b.envoi === "buyer" ? "Remis par l'acheteur·euse" : b.beneficiaire_email}
        </span>
      </td>
      <td className="whitespace-nowrap px-4 py-3 text-right tabular-nums text-encre">
        {b.places_utilisees} / {b.places}
        {b.places === 2 && <span className="block text-xs text-texte-discret">duo</span>}
      </td>
      <td className="whitespace-nowrap px-4 py-3 text-right tabular-nums text-encre">{euros(b.montant_cents)}</td>
      <td className="px-4 py-3">
        <span className={`inline-block whitespace-nowrap rounded-full px-2 py-0.5 text-xs font-semibold ring-1 ring-inset ${TEINTES[b.etat] ?? TEINTES.pending}`} data-testid="bon-etat">
          {b.etat_libelle}
        </span>
        {detailEtat && <span className="mt-1 block text-xs text-texte-discret">{detailEtat}</span>}
      </td>
      <td className="px-4 py-3 text-right">
        <span className="flex flex-col items-end gap-1">
          {b.etat === "scheduled" && (
            <button
              type="button"
              className={`${bouton} min-h-9 bg-white px-3 text-sm text-encre ring-1 ring-inset ring-filet-champ`}
              aria-disabled={envoyer.isPending}
              onClick={() =>
                envoyer.mutate(b.id, {
                  onSuccess: () => annoncer(`Bon ${b.code} envoyé à ${b.beneficiaire}.`),
                  onError: (e) => setErreur(messageErreur(e)),
                })
              }
            >
              Envoyer maintenant
            </button>
          )}
          {annulable && !confirme && (
            <button ref={gesteAnnuler} type="button" className={`${bouton} min-h-9 px-3 text-sm text-alerte`} onClick={() => setConfirme(true)}>
              Annuler le bon
            </button>
          )}
          {confirme && (
            <ConfirmationEnLigne
              texte={`Annuler le bon ${b.code} ? Son code ne marchera plus. Un remboursement éventuel se fait dans Administratif.`}
              libelle="Annuler le bon"
              libelleRetour="Garder"
              danger
              envoi={annuler.isPending}
              onConfirmer={() =>
                annuler.mutate(b.id, {
                  onSuccess: () => annoncer(`Bon ${b.code} annulé.`),
                  onError: (e) => setErreur(messageErreur(e)),
                  onSettled: () => setConfirme(false),
                })
              }
              onAnnuler={() => {
                setConfirme(false);
                gesteAnnuler.current?.focus();
              }}
            />
          )}
          {erreur && (
            <span role="alert" className="text-xs font-bold text-alerte">
              {erreur}
            </span>
          )}
        </span>
      </td>
    </tr>
  );
}
