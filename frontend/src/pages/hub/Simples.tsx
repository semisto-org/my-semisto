import { useCallback, useEffect, useId, useRef, useState, type FormEvent, type ReactNode, type RefObject } from "react";
import { ApiError } from "../../api/client";
import { useAccueil, useFinances, useFiscalite, useGoogle, useLangue, useReglagesSimples, type ReglagesSimples } from "../../api/hubSimples";
import { bouton, CadreReglages, carte, champ, etiquette, useAdminDuHub } from "./CadreReglages";

// Les réglages simples du hub (C7), d'après les écrans v1 `/hub_settings/…` :
// la langue par défaut, les deux réglages Finances, la fiscalité (taux de TVA
// et tarif kilométrique), l'écran d'accueil et la synchronisation Google
// Agenda. Chaque écran lit GET /my/hub/reglages/simples et écrit par la route
// `/hub_settings/…` que la v1 appelle. Admins du hub.

// Le message du modèle (422 `invalid` avec `messages`), sinon le repli.
export function raison(x: unknown, repli: string) {
  if (x instanceof ApiError) {
    const m = (x.details as { error?: { messages?: string[] } }).error?.messages;
    if (m && m.length > 0) return m.join(" ");
  }
  return repli;
}

// Ce qui s'est passé, dit à voix haute : un succès dans `role=status` (le focus
// reste où il est), un refus dans une alerte qui prend le focus. Le même
// message répété se rejoue (clé n).
type Message = { texte: string; refus: boolean; n: number } | null;
export function useMessage(): [Message, (texte: string, refus?: boolean) => void, RefObject<HTMLParagraphElement | null>] {
  const [message, poser] = useState<Message>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const tour = message?.refus ? message.n : undefined;
  useEffect(() => {
    if (tour !== undefined) alerte.current?.focus();
  }, [tour]);
  const dire = useCallback((texte: string, refus = false) => poser((av) => ({ texte, refus, n: (av?.n ?? 0) + 1 })), []);
  return [message, dire, alerte];
}

export function Annonce({ message, alerte }: { message: Message; alerte: RefObject<HTMLParagraphElement | null> }) {
  return (
    <>
      <p role="status" className="m-0 font-bold text-lichen-700 empty:sr-only" data-testid="reglages-annonce">
        {message && !message.refus ? message.texte : ""}
      </p>
      {message?.refus && (
        <p key={message.n} ref={alerte} tabIndex={-1} role="alert" className="m-0 font-bold text-danger-700 focus:outline-none" data-testid="reglages-refus">
          {message.texte}
        </p>
      )}
    </>
  );
}

function Ecran({ titre, ecran, children }: { titre: string; ecran: string; children: (d: ReglagesSimples) => ReactNode }) {
  const admin = useAdminDuHub();
  const requete = useReglagesSimples(admin === true);
  return (
    <CadreReglages titre={titre} ecran={ecran} admin={admin} requete={requete}>
      {children}
    </CadreReglages>
  );
}

function Enregistrer({ enCours, children = "Enregistrer", testId }: { enCours: boolean; children?: ReactNode; testId?: string }) {
  return (
    <button type="submit" aria-disabled={enCours} className={`${bouton} self-start bg-brand-600 text-white aria-disabled:opacity-60`} data-testid={testId}>
      {enCours ? "Enregistrement…" : children}
    </button>
  );
}

function Champ({ id, label, aide, children }: { id: string; label: string; aide?: ReactNode; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-1">
      <label htmlFor={id} className={etiquette}>
        {label}
      </label>
      {children}
      {aide && (
        <p id={`${id}-aide`} className="m-0 text-sm text-loam-600">
          {aide}
        </p>
      )}
    </div>
  );
}

// ── Langue ─────────────────────────────────────────────────────────────────

export function Langue() {
  return <Ecran titre="Langue" ecran="langue">{(d) => <FormLangue d={d} />}</Ecran>;
}

function FormLangue({ d }: { d: ReglagesSimples }) {
  const [valeur, setValeur] = useState(d.langue.actuelle);
  const [message, dire, alerte] = useMessage();
  const changer = useLangue();
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (changer.isPending) return;
    changer.mutate(valeur, {
      onSuccess: () => dire(`Langue par défaut enregistrée : ${d.langue.choix.find((c) => c.cle === valeur)?.libelle ?? valeur}.`),
      onError: (x) => dire(raison(x, "La langue n'a pas été enregistrée. Réessaie."), true),
    });
  };
  return (
    <form onSubmit={envoyer} className={`${carte} flex max-w-xl flex-col gap-4 p-5`}>
      <p className="m-0 text-loam-700">
        La langue que voit une personne du hub qui n'a pas choisi la sienne, et celle des comptes créés par invitation. Chacun peut toujours choisir sa langue
        dans son compte.
      </p>
      <Champ id="langue" label="Langue par défaut du hub">
        <select id="langue" value={valeur} onChange={(e) => setValeur(e.target.value)} className={champ} data-testid="langue-choix">
          {d.langue.choix.map((c) => (
            <option key={c.cle} value={c.cle}>
              {c.libelle}
            </option>
          ))}
        </select>
      </Champ>
      <Annonce message={message} alerte={alerte} />
      <Enregistrer enCours={changer.isPending} testId="langue-enregistrer" />
    </form>
  );
}

// ── Finances ───────────────────────────────────────────────────────────────

export function Finances() {
  return <Ecran titre="Finances" ecran="finances">{(d) => <FormFinances d={d} />}</Ecran>;
}

function FormFinances({ d }: { d: ReglagesSimples }) {
  const [mois, setMois] = useState(String(d.finances.mois_securite ?? "3").replace(".", ","));
  const [taux, setTaux] = useState(d.finances.taux_horaire ?? "");
  const [message, dire, alerte] = useMessage();
  const changer = useFinances();
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (changer.isPending) return;
    const m = Number(mois.replace(",", "."));
    if (!Number.isFinite(m) || m < 0.5 || m > 24) return dire("Le seuil de sécurité va de 0,5 à 24 mois.", true);
    changer.mutate(
      { safety_months: String(m), reference_hourly_rate_euros: taux.trim() },
      {
        onSuccess: () => dire("Réglages des Finances enregistrés."),
        onError: (x) => dire(raison(x, "Les réglages n'ont pas été enregistrés. Réessaie."), true),
      },
    );
  };
  return (
    <form onSubmit={envoyer} className={`${carte} flex max-w-xl flex-col gap-4 p-5`} noValidate>
      <p className="m-0 text-loam-700">Les deux réglages de la lentille Finances. Ils ne changent aucune pièce : seulement la façon dont les écrans les lisent.</p>
      <Champ
        id="finances-mois"
        label="Seuil de sécurité (mois de charges courantes)"
        aide="En dessous, la trésorerie est « tendue » ; la projection qui passe sous ce seuil la rend « à surveiller ». Par défaut : 3 mois. De 0,5 à 24."
      >
        <input id="finances-mois" inputMode="decimal" value={mois} onChange={(e) => setMois(e.target.value)} aria-describedby="finances-mois-aide" className={`${champ} tabular-nums`} data-testid="finances-mois" />
      </Champ>
      <Champ
        id="finances-taux"
        label="Taux horaire de référence du Design Lab (€ HT)"
        aide="Laissé vide, aucun écran ne compare les projets à un repère ni ne valorise les heures hors forfait. À fixer quand l'équipe l'a décidé."
      >
        <input
          id="finances-taux"
          inputMode="decimal"
          value={taux}
          placeholder="Non fixé"
          onChange={(e) => setTaux(e.target.value)}
          aria-describedby="finances-taux-aide"
          className={`${champ} tabular-nums`}
          data-testid="finances-taux"
        />
      </Champ>
      <Annonce message={message} alerte={alerte} />
      <Enregistrer enCours={changer.isPending} testId="finances-enregistrer" />
    </form>
  );
}

// ── Fiscalité ──────────────────────────────────────────────────────────────

export function Fiscalite() {
  return <Ecran titre="Fiscalité" ecran="fiscalite">{(d) => <FormFiscalite d={d} />}</Ecran>;
}

function FormFiscalite({ d }: { d: ReglagesSimples }) {
  const [tva, setTva] = useState(d.fiscalite.taux_tva);
  const [km, setKm] = useState(d.fiscalite.tarif_km);
  const [message, dire, alerte] = useMessage();
  const changer = useFiscalite();
  const f = d.fiscalite;
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (changer.isPending) return;
    if (!tva.trim()) return dire("Indique au moins un taux de TVA.", true);
    changer.mutate(
      { vat_rates_text: tva, mileage_rate_euros: km },
      {
        onSuccess: () => dire("Fiscalité enregistrée."),
        onError: (x) => dire(raison(x, "La fiscalité n'a pas été enregistrée. Réessaie."), true),
      },
    );
  };
  return (
    <form onSubmit={envoyer} className={`${carte} flex max-w-xl flex-col gap-4 p-5`} noValidate>
      <p className="m-0 text-loam-700">Les taux de TVA proposés dans les finances de ce hub, et le tarif des notes de frais kilométriques. Aucun taux de pays n'est fixé ailleurs.</p>
      <Champ id="fiscalite-tva" label="Taux de TVA (%)" aide="Séparés par des virgules ; décimales avec un point. Par exemple « 0, 6, 12, 21 ».">
        <input id="fiscalite-tva" value={tva} onChange={(e) => setTva(e.target.value)} aria-describedby="fiscalite-tva-aide" className={`${champ} tabular-nums`} data-testid="fiscalite-tva" />
      </Champ>
      <Champ
        id="fiscalite-km"
        label="Tarif kilométrique (€ par km)"
        aide={
          <>
            Copié dans chaque note de frais à sa soumission : le changer ne modifie pas les notes existantes.
            {f.plafond_km && (
              <span className={`mt-1 block ${f.au_dessus_du_plafond ? "font-bold text-danger-700" : ""}`} data-testid="fiscalite-plafond">
                {f.au_dessus_du_plafond
                  ? `Au-dessus du plafond légal de ${f.plafond_km} € par km : l'excédent devient un revenu imposable pour la personne remboursée.`
                  : `Plafond légal en vigueur : ${f.plafond_km} € par km (indemnité de la fonction publique fédérale, qui plafonne aussi les frais réels des volontaires).`}
              </span>
            )}
          </>
        }
      >
        <input id="fiscalite-km" inputMode="decimal" value={km} onChange={(e) => setKm(e.target.value)} aria-describedby="fiscalite-km-aide" className={`${champ} tabular-nums`} data-testid="fiscalite-km" />
      </Champ>
      <Annonce message={message} alerte={alerte} />
      <Enregistrer enCours={changer.isPending} testId="fiscalite-enregistrer" />
      <p className="m-0 text-sm text-loam-600">
        « Exonéré » et « Intracommunautaire » sont toujours proposés, en plus de ces taux. Les dépenses proposent aussi « TVA non déductible » (ticket de caisse
        sans facture : le TTC est le coût, rien n'est récupéré).
      </p>
    </form>
  );
}

// ── Un interrupteur (écran d'accueil, Google Agenda) ───────────────────────

function Interrupteur({
  allume,
  etats,
  corps,
  boutons,
  enCours,
  onBasculer,
  testId,
  children,
}: {
  allume: boolean;
  etats: [string, string];
  corps: [string, string];
  boutons: [string, string];
  enCours: boolean;
  onBasculer: () => void;
  testId: string;
  children?: ReactNode;
}) {
  const idEtat = useId();
  return (
    <section className={`${carte} flex max-w-xl flex-col gap-4 p-5`} aria-labelledby={idEtat}>
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="min-w-0 flex-1">
          <p id={idEtat} className="m-0">
            <span
              className={`inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 text-sm font-bold ${allume ? "bg-lichen-100 text-lichen-700" : "bg-loam-900/5 text-loam-700"}`}
              data-testid={`${testId}-etat`}
            >
              <span aria-hidden="true" className={`h-2 w-2 rounded-full ${allume ? "bg-lichen-700" : "bg-loam-600"}`} />
              {allume ? etats[0] : etats[1]}
            </span>
          </p>
          <p className="mb-0 mt-2 text-loam-700">{allume ? corps[0] : corps[1]}</p>
        </div>
        <button
          type="button"
          aria-disabled={enCours}
          onClick={() => {
            if (!enCours) onBasculer();
          }}
          className={`${bouton} flex-none aria-disabled:opacity-60 ${allume ? "border border-loam-900/20 text-loam-900" : "bg-brand-600 text-white"}`}
          data-testid={`${testId}-basculer`}
        >
          {allume ? boutons[0] : boutons[1]}
        </button>
      </div>
      {children}
    </section>
  );
}

// ── Écran d'accueil ────────────────────────────────────────────────────────

export function Accueil() {
  return <Ecran titre="Écran d'accueil" ecran="accueil">{(d) => <EcranAccueil d={d} />}</Ecran>;
}

function EcranAccueil({ d }: { d: ReglagesSimples }) {
  const [message, dire, alerte] = useMessage();
  const basculer = useAccueil();
  const a = d.accueil;
  const n = a.en_attente.length;
  return (
    <>
      <p className="m-0 max-w-2xl text-loam-700">L'écran public qui fait entrer l'équipe : chacun clique sur son nom, pose son mot de passe et arrive chez lui.</p>
      <Annonce message={message} alerte={alerte} />
      <Interrupteur
        allume={a.allume}
        etats={["Allumé", "Éteint"]}
        corps={["L'écran répond, sans mot de passe, à qui connaît l'adresse.", "L'adresse ne répond pas. Rien n'annonce que cet écran existe."]}
        boutons={["Éteindre l'écran", "Allumer l'écran"]}
        enCours={basculer.isPending}
        onBasculer={() =>
          basculer.mutate(!a.allume, {
            onSuccess: () => dire(a.allume ? "L'écran d'accueil est éteint." : "L'écran d'accueil est allumé."),
            onError: (x) => dire(raison(x, "Rien n'a changé. Réessaie."), true),
          })
        }
        testId="accueil"
      >
        {a.allume && a.adresse && (
          <div className="border-t border-loam-900/10 pt-4">
            <p className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">Adresse à projeter</p>
            <p className="m-0 mt-1 break-all font-mono text-brand-700" data-testid="accueil-adresse">
              {a.adresse}
            </p>
          </div>
        )}
      </Interrupteur>
      <section className={`${carte} flex max-w-xl flex-col gap-2 p-5`} aria-labelledby="accueil-attente">
        <h2 id="accueil-attente" className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">
          Qui attend encore
        </h2>
        <p className="m-0 font-bold text-loam-900" data-testid="accueil-nombre">
          {n === 0 ? "Personne n'attend : tous les membres du hub ont déjà rejoint." : n === 1 ? "1 personne n'est pas encore entrée." : `${n} personnes ne sont pas encore entrées.`}
        </p>
        {n > 0 && (
          <ul className="m-0 flex list-none flex-col gap-1 p-0 text-loam-700">
            {a.en_attente.map((p) => (
              <li key={p.id} className="break-words">
                {p.nom}
              </li>
            ))}
          </ul>
        )}
        <p className="m-0 text-sm text-loam-600">La liste se vide toute seule : dès qu'une personne a posé son mot de passe, elle n'y figure plus.</p>
      </section>
      <p className="m-0 max-w-xl text-sm text-loam-600">Allumé, cet écran est accessible sans mot de passe. Éteins-le quand l'équipe est entrée.</p>
    </>
  );
}

// ── Google Agenda ──────────────────────────────────────────────────────────

export function Google() {
  return <Ecran titre="Google Agenda" ecran="google">{(d) => <EcranGoogle d={d} />}</Ecran>;
}

function EcranGoogle({ d }: { d: ReglagesSimples }) {
  const [message, dire, alerte] = useMessage();
  const basculer = useGoogle();
  const g = d.google;
  return (
    <>
      <p className="m-0 max-w-2xl text-loam-700">
        Les événements de ce hub arrivent dans l'agenda Google de leurs participants. La synchronisation va dans un seul sens : My Semisto écrit dans Google,
        jamais l'inverse.
      </p>
      <Annonce message={message} alerte={alerte} />
      <Interrupteur
        allume={g.allume}
        etats={["Allumée", "Éteinte"]}
        corps={[
          "Les événements de ce hub sont poussés dans l'agenda Google et les invités sont prévenus par Google.",
          "Rien n'est envoyé à Google. Chacun peut toujours ajouter un événement à son agenda avec le fichier .ics.",
        ]}
        boutons={["Éteindre", "Allumer"]}
        enCours={basculer.isPending}
        onBasculer={() =>
          basculer.mutate(!g.allume, {
            onSuccess: () => dire(g.allume ? "La synchronisation Google Agenda est éteinte pour ce hub." : "La synchronisation Google Agenda est allumée pour ce hub."),
            onError: (x) => dire(raison(x, "Rien n'a changé. Réessaie."), true),
          })
        }
        testId="google"
      >
        <div className="border-t border-loam-900/10 pt-4">
          <p className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">Compte Google utilisé</p>
          <p className="m-0 mt-1 break-all font-mono text-brand-700" data-testid="google-compte">
            {g.compte}
          </p>
        </div>
        <div className="border-t border-loam-900/10 pt-4">
          <p className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">Configuration</p>
          {g.configure ? (
            <p className="m-0 mt-1 text-lichen-700" data-testid="google-config">
              Les identifiants Google sont en place.
            </p>
          ) : (
            <>
              <p className="m-0 mt-1 font-bold text-danger-700" data-testid="google-config">
                Les identifiants Google ne sont pas en place : rien ne partira, même allumée.
              </p>
              {g.manque.length > 0 && (
                <ul className="m-0 mt-1 list-disc pl-5 text-sm text-loam-700">
                  {g.manque.map((m) => (
                    <li key={m} className="break-all">
                      {m}
                    </li>
                  ))}
                </ul>
              )}
            </>
          )}
        </div>
      </Interrupteur>
      <p className="m-0 max-w-xl text-sm text-loam-600">
        Une fois allumée, chaque création, modification ou annulation d'un événement part réellement dans les agendas, et les personnes hors @semisto.org
        reçoivent une invitation Google par e-mail.
      </p>
    </>
  );
}
