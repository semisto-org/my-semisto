import { useEffect, useRef, useState, type ReactNode } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useClosing, useFinances, type Contribution, type PageFinances } from "../../api/academyFinances";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { bouton, carte, focus } from "./CadreAcademy";
import { EnteteSession, Lien, euros } from "./EnteteSession";
import { FilSession } from "./Presences";

// L'onglet « Bilan » d'une session, d'après l'écran v1 `participant_lists/finances` :
// est-ce que la formation rentre dans ses frais ? Les quatre chiffres de tête,
// l'attendu et le reste à encaisser, la contribution au pot commun (ou le
// décompte Semisto Experience) avec sa clôture, puis d'où vient chaque euro :
// inscriptions, autres recettes, dépenses. Aucune saisie : l'Administratif
// garde les gestes, et son lien n'apparaît qu'à qui y a accès.

const titreSection = "m-0 text-lg font-extrabold text-encre outline-none";
const petitTitre = "text-xs font-bold uppercase tracking-[0.08em] text-texte-discret";
const cellule = "px-4 py-2.5";

const dateCourte = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso}T12:00:00Z`));
const dateLongue = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso}T12:00:00Z`));

// Un solde se lit à sa couleur, mais jamais à elle seule : le signe est dans le montant.
const teinteSolde = (cents: number) => (cents > 0 ? "text-encre" : cents < 0 ? "text-ton-erreur" : "text-encre-douce");

export function closingErrorText(e: unknown): string {
  const code = e instanceof ApiError ? e.code : null;
  if (code === "figures_changed") return "Le bilan a bougé depuis l'ouverture de la page : relis les montants avant de clôturer.";
  if (code === "already_closed") return "Ce bilan vient d'être clôturé par quelqu'un d'autre.";
  if (code === "not_closed") return "Ce bilan a déjà été rouvert.";
  if (code === "forbidden") return "Tu n'as pas le droit de faire ce geste sur ce bilan.";
  if (code === "not_applicable") return "Ce bilan ne relève d'aucune règle de contribution : il ne se clôture pas.";
  if (code === "read_only_project") return "Tu ne fais que lire cette session : le bilan ne se clôture pas d'ici.";
  return "Le geste n'a pas abouti. Réessaie dans un instant.";
}

export function Finances() {
  const { id } = useParams();
  const page = useFinances(id);
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <FilSession id={id} nom={page.data?.entete.session.nom} page="Bilan" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du bilan…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le bilan.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <EnteteSession entete={page.data.entete} actif="finances" />
          <Bilan page={page.data} />
        </>
      )}
    </div>
  );
}

function Bilan({ page }: { page: PageFinances }) {
  const [annonce, setAnnonce] = useState("");
  const s = page.summary;
  const lienDepense = page.record_expense_url && (
    <Lien url={page.record_expense_url} className={`${bouton} border border-encre/20 bg-white text-encre`}>
      Saisir une dépense
    </Lien>
  );

  return (
    <div className="flex flex-col gap-6">
      <div className="flex flex-col gap-1">
        <h2 className="m-0 text-2xl font-extrabold text-encre">Bilan de la formation</h2>
        <p className="m-0 text-texte-discret">Ce qui est rentré, ce qui reste dû, ce qui a été dépensé, pour cette formation seulement. Recettes, dépenses et solde sont hors TVA.</p>
      </div>
      <p role="status" className="sr-only" data-testid="bilan-annonce">
        {annonce}
      </p>

      {!page.anything ? (
        <>
          <section className={`${carte} flex flex-col items-start gap-3 p-6`} data-testid="bilan-vide">
            <h3 className="m-0 text-lg font-extrabold text-encre">Aucun mouvement pour cette formation</h3>
            <p className="m-0 text-encre-douce">Rien n'est encore entré ni sorti : ni inscription encaissée, ni recette, ni dépense rattachée.</p>
            {lienDepense}
          </section>
          {/* La section reste montée après un geste (rouvrir un bilan vide) : le focus a toujours où aller. */}
          {page.contribution && <Cloture listId={page.id} c={page.contribution} annoncer={setAnnonce} />}
        </>
      ) : (
        <>
          <dl className="m-0 grid gap-px overflow-hidden rounded-2xl border border-encre/10 bg-encre/7 sm:grid-cols-2 lg:grid-cols-4" data-testid="bilan-resume">
            <Chiffre libelle="Encaissé" montant={s.collected_excl_vat_cents}>
              {s.collected_cents !== s.collected_excl_vat_cents && <span className="block text-sm text-texte-discret">{euros(s.collected_cents)} TVA comprise</span>}
              {s.pending_cents > 0 && <span className="block text-sm text-ton-attention">+ {euros(s.pending_cents)} TVAC en attente</span>}
            </Chiffre>
            <Chiffre libelle="Autres recettes" montant={s.other_revenue_excl_vat_cents} />
            <Chiffre libelle="Dépenses" montant={s.expenses_cents} />
            <Chiffre libelle="Solde net" montant={s.net_cents} teinte={teinteSolde(s.net_cents)} />
          </dl>

          {page.contribution && <Cloture listId={page.id} c={page.contribution} annoncer={setAnnonce} />}

          {s.expected_cents > 0 && (
            <section
              aria-label="Attendu et reste à encaisser"
              className={`flex flex-wrap items-baseline gap-x-8 gap-y-2 rounded-2xl border px-5 py-4 ${s.outstanding_cents > 0 ? "border-ton-attention/20 bg-tuile-ble/50" : "border-encre/10 bg-white"}`}
              data-testid="bilan-attendu"
            >
              <p className="m-0">
                <span className={petitTitre}>Attendu</span> <span className="ml-2 text-lg font-bold tabular-nums text-encre">{euros(s.expected_cents)}</span>
              </p>
              <p className="m-0">
                <span className={petitTitre}>Reste à encaisser</span>{" "}
                <span className={`ml-2 text-lg font-bold tabular-nums ${s.outstanding_cents > 0 ? "text-ton-attention" : "text-texte-discret"}`}>{euros(s.outstanding_cents)}</span>
              </p>
              {s.discounts_cents > 0 && (
                <p className="m-0">
                  <span className={petitTitre}>Codes promo</span> <span className="ml-2 text-lg font-bold tabular-nums text-encre">{euros(s.discounts_cents)}</span>
                </p>
              )}
              <p className="m-0 basis-full text-sm text-texte-discret">
                {euros(s.expected_cents)} engagés par les inscriptions, {euros(s.collected_cents)} encaissés, TVA comprise.
              </p>
            </section>
          )}

          <Tableau titre="Inscriptions" id="bilan-inscriptions" nombre={page.registrations.length} vide="Aucune inscription payante pour l'instant.">
            {page.registrations.length > 0 && (
              <table className="min-w-full border-collapse text-[15px]">
                <caption className="sr-only">Inscriptions, TVA comprise, les impayés en tête</caption>
                <thead>
                  <tr className="border-b border-encre/10 bg-fond-vide text-left text-xs font-bold uppercase tracking-wide text-texte-discret">
                    <th scope="col" className={`${cellule} sticky left-0 z-10 bg-fond-vide`}>
                      Participant·e
                    </th>
                    <th scope="col" className={cellule}>
                      Tarif
                    </th>
                    <th scope="col" className={`${cellule} text-right`}>
                      Attendu
                    </th>
                    <th scope="col" className={`${cellule} text-right`}>
                      Encaissé
                    </th>
                    <th scope="col" className={`${cellule} whitespace-nowrap`}>
                      Dernier paiement
                    </th>
                    <th scope="col" className={`${cellule} text-right`}>
                      Reste
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {page.registrations.map((r) => (
                    <tr key={r.id} className="border-b border-encre/7 last:border-0" data-testid="bilan-inscription">
                      <th scope="row" className={`${cellule} sticky left-0 z-10 bg-white text-left font-normal`}>
                        <Lien url={r.url} className={`inline-flex min-h-11 items-center whitespace-nowrap font-bold text-encre underline-offset-2 hover:underline ${focus}`}>
                          {r.name}
                        </Lien>
                        {r.status !== "confirmed" && <span className="ml-1.5 whitespace-nowrap rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-encre-douce">{r.status_label}</span>}
                      </th>
                      <td className={`${cellule} text-encre-douce`}>
                        {r.category}
                        {r.packs.map((p) => (
                          <span key={p} className="ml-1 whitespace-nowrap rounded-full bg-tuile-lavande px-2 py-0.5 text-xs text-encre-douce">
                            {p}
                          </span>
                        ))}
                      </td>
                      <td className={`${cellule} whitespace-nowrap text-right tabular-nums text-encre`}>{euros(r.expected_cents)}</td>
                      <td className={`${cellule} whitespace-nowrap text-right tabular-nums text-encre`}>{euros(r.paid_cents)}</td>
                      <td className={`${cellule} whitespace-nowrap tabular-nums text-texte-discret`}>{r.last_paid_on ? dateCourte(r.last_paid_on) : "Aucun"}</td>
                      <td className={`${cellule} whitespace-nowrap text-right font-bold tabular-nums ${r.outstanding_cents > 0 ? "text-ton-erreur" : "text-texte-discret"}`}>{euros(r.outstanding_cents)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Tableau>

          <Tableau titre="Autres recettes" id="bilan-recettes" nombre={page.revenues.length} vide="Aucune autre recette rattachée à cette formation.">
            {page.revenues.length > 0 && (
              <table className="min-w-full border-collapse text-[15px]">
                <caption className="sr-only">Autres recettes, la part hors TVA affectée à cette formation</caption>
                <thead>
                  <tr className="border-b border-encre/10 bg-fond-vide text-left text-xs font-bold uppercase tracking-wide text-texte-discret">
                    <th scope="col" className={cellule}>
                      Libellé
                    </th>
                    <th scope="col" className={cellule}>
                      Date
                    </th>
                    <th scope="col" className={`${cellule} text-right`}>
                      Montant
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {page.revenues.map((r) => (
                    <tr key={r.id} className="border-b border-encre/7 last:border-0" data-testid="bilan-recette">
                      <th scope="row" className={`${cellule} min-w-40 text-left font-bold text-encre`}>
                        {r.name}
                      </th>
                      <td className={`${cellule} whitespace-nowrap tabular-nums text-texte-discret`}>{r.date ? dateCourte(r.date) : "Sans date"}</td>
                      <td className={`${cellule} whitespace-nowrap text-right tabular-nums text-encre`}>{euros(r.amount_cents)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Tableau>

          <Tableau titre="Dépenses" id="bilan-depenses" nombre={page.expenses.length} vide="Aucune dépense rattachée à cette formation." action={lienDepense}>
            {page.expenses.length > 0 && (
              <table className="min-w-full border-collapse text-[15px]">
                <caption className="sr-only">Dépenses, la part hors TVA affectée à cette formation</caption>
                <thead>
                  <tr className="border-b border-encre/10 bg-fond-vide text-left text-xs font-bold uppercase tracking-wide text-texte-discret">
                    <th scope="col" className={cellule}>
                      Libellé
                    </th>
                    <th scope="col" className={cellule}>
                      Date
                    </th>
                    <th scope="col" className={cellule}>
                      Catégorie
                    </th>
                    <th scope="col" className={`${cellule} text-right`}>
                      Part affectée
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {page.expenses.map((e) => (
                    <tr key={e.id} className="border-b border-encre/7 last:border-0" data-testid="bilan-depense">
                      <th scope="row" className={`${cellule} min-w-40 text-left font-bold text-encre`}>
                        {e.name}
                      </th>
                      <td className={`${cellule} whitespace-nowrap tabular-nums text-texte-discret`}>{e.date ? dateCourte(e.date) : "Sans date"}</td>
                      <td className={`${cellule} text-encre-douce`}>{e.category ?? "Sans catégorie"}</td>
                      <td className={`${cellule} whitespace-nowrap text-right`}>
                        <span className="font-bold tabular-nums text-encre">{euros(e.amount_cents)}</span>
                        {e.total_excl_vat_cents !== null && <span className="block text-xs text-texte-discret">part de {euros(e.total_excl_vat_cents)}</span>}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Tableau>

          <p className="m-0 text-sm text-texte-discret">
            Recettes, dépenses et solde sont hors TVA ; ce que les participant·es doivent et paient (Attendu, Encaissé et Reste par personne) est TVA comprise. Recettes : inscriptions encaissées et recettes de l'Administratif rattachées à cette formation. Dépenses : la part affectée de chaque dépense de l'Administratif. Les montants se
            saisissent dans l'Administratif.
          </p>
        </>
      )}
    </div>
  );
}

function Chiffre({ libelle, montant, teinte = "text-encre", children }: { libelle: string; montant: number; teinte?: string; children?: ReactNode }) {
  return (
    <div className="flex flex-col gap-1 bg-white px-5 py-4">
      <dt className={petitTitre}>{libelle}</dt>
      <dd className={`m-0 text-2xl font-extrabold tabular-nums ${teinte}`}>{euros(montant)}</dd>
      {children && <dd className="m-0">{children}</dd>}
    </div>
  );
}

// Un tableau qui défile DANS son cadre (la page ne défile jamais de côté),
// atteignable au clavier, avec son titre et son nombre de lignes.
function Tableau({ titre, id, nombre, vide, action, children }: { titre: string; id: string; nombre: number; vide: string; action?: ReactNode; children: ReactNode }) {
  return (
    <section aria-labelledby={`${id}-titre`} className="flex flex-col gap-3" data-testid={id}>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h3 id={`${id}-titre`} className={titreSection}>
          {titre} <span className="font-semibold text-texte-discret">({nombre})</span>
        </h3>
        {action}
      </div>
      {nombre > 0 ? (
        <div role="region" aria-labelledby={`${id}-titre`} tabIndex={0} className={`overflow-x-auto rounded-2xl border border-encre/10 bg-white ${focus}`}>
          {children}
        </div>
      ) : (
        <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">{vide}</p>
      )}
    </section>
  );
}

// ── La contribution (ou le décompte Experience) et sa clôture ──────────────
function Cloture({ listId, c, annoncer }: { listId: number; c: Contribution; annoncer: (t: string) => void }) {
  const { close, reopen } = useClosing(listId);
  const [ouvert, setOuvert] = useState<"close" | "reopen" | null>(null);
  const [erreur, setErreur] = useState<{ texte: string; n: number } | null>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const ouvreur = useRef<HTMLButtonElement>(null);
  // Le focus part après le rendu qui a changé le bouton : le titre après un geste réussi, l'alerte après un refus,
  // le bouton qui l'avait ouverte quand on annule la confirmation.
  type Cible = "titre" | "alerte" | "ouvreur";
  const [viser, setViser] = useState<{ cible: Cible; n: number } | null>(null);
  useEffect(() => {
    if (viser) ({ titre: titre.current, alerte: alerte.current, ouvreur: ouvreur.current ?? titre.current })[viser.cible]?.focus();
  }, [viser]);
  const focusSur = (cible: Cible) => setViser((v) => ({ cible, n: (v?.n ?? 0) + 1 }));
  const enCours = close.isPending || reopen.isPending;
  const ferme = c.status === "closed";
  const experience = c.kind === "experience" ? c.experience : undefined;
  const pole = c.pole;
  const nomPole = pole ? `pot ${pole.label}` : "pot du pôle";
  const nomPot = experience?.pot_name ?? "sans projet";

  const refus = (x: unknown) => {
    setOuvert(null);
    setErreur((e) => ({ texte: closingErrorText(x), n: (e?.n ?? 0) + 1 }));
    focusSur("alerte");
  };

  const cloturer = () => {
    if (enCours || !c.figures) return;
    annoncer("");
    close.mutate(c.figures, {
      onSuccess: () => {
        setOuvert(null);
        setErreur(null);
        annoncer("Bilan clôturé : la contribution est comptée dans les pots.");
        focusSur("titre");
      },
      onError: refus,
    });
  };
  const rouvrir = () => {
    if (enCours) return;
    annoncer("");
    reopen.mutate(undefined, {
      onSuccess: () => {
        setOuvert(null);
        setErreur(null);
        annoncer("Bilan rouvert : la contribution sort des pots jusqu'à la prochaine clôture.");
        focusSur("titre");
      },
      onError: refus,
    });
  };

  const texteCloture = experience
    ? `Clôturer fige le décompte : ${euros(experience.trainer_cents)} au ou à la formateur·rice, ${euros(experience.pole_cents)} au pot Academy, ${euros(experience.project_cents)} au pot du projet. Continuer ?`
    : `Clôturer fige le partage : ${euros(pole?.common_pot_cents ?? 0)} au pot commun, ${euros(pole?.pole_pot_cents ?? 0)} au ${nomPole}. Toutes les dépenses sont-elles saisies ?`;

  return (
    <section
      aria-labelledby="bilan-contribution-titre"
      className={`flex flex-col gap-3 rounded-2xl border px-5 py-4 ${ferme ? "border-ton-succes/20 bg-tuile-pousse/40" : "border-encre/10 bg-white"}`}
      data-testid="bilan-contribution"
      data-status={c.status}
    >
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <h3 id="bilan-contribution-titre" ref={titre} tabIndex={-1} className={titreSection}>
          {experience ? "Décompte Semisto Experience" : "Contribution au pot commun"}
        </h3>
        <p className={`m-0 text-sm font-semibold ${ferme ? "text-ton-succes" : "text-ton-attention"}`} data-testid="bilan-etat">
          {ferme && c.closed_on ? `Bilan clôturé le ${dateLongue(c.closed_on)}${c.closed_by ? ` par ${c.closed_by}` : ""}` : "Estimation : le bilan est encore ouvert"}
        </p>
      </div>

      {pole && (
        <>
          <p className="m-0 text-sm text-encre-douce">
            {pole.rate_percent} % du bénéfice net au pot commun de Semisto, {pole.pole_rate_percent} % au {nomPole}.
          </p>
          <dl className="m-0 grid gap-px overflow-hidden rounded-xl border border-encre/10 bg-encre/7 sm:grid-cols-3">
            <Chiffre libelle="Bénéfice net" montant={c.net_cents} teinte={teinteSolde(c.net_cents)} />
            <Chiffre libelle={`Pot commun (${pole.rate_percent} %)`} montant={pole.common_pot_cents} />
            <Chiffre libelle={`Pot ${pole.label} (${pole.pole_rate_percent} %)`} montant={pole.pole_pot_cents} teinte={teinteSolde(pole.pole_pot_cents)} />
          </dl>
          {c.net_cents < 0 && <p className="m-0 text-sm text-encre-douce">Pas de bénéfice : rien au pot commun, la perte reste à charge du {nomPole}.</p>}
        </>
      )}

      {experience &&
        (experience.rule ? (
          <>
            <p className="m-0 text-sm text-encre-douce">
              Répartition du {dateLongue(experience.rule.effective_from)} : {experience.rule.trainer_percent} % au ou à la formateur·rice, {experience.rule.pole_percent} % au pot Academy,{" "}
              {experience.rule.project_percent} % au pot « {nomPot} ». Rien au pot commun.
            </p>
            <dl className="m-0 flex flex-col divide-y divide-encre/7 rounded-xl border border-encre/10 bg-white text-[15px]" data-testid="bilan-decompte">
              {(
                [
                  ["Recette hors TVA", experience.revenue_cents],
                  ["Frais remboursés au ou à la formateur·rice", -experience.reimbursed_cents],
                  ["Bénéfice net", experience.net_cents],
                  [`Part du ou de la formateur·rice (${experience.rule.trainer_percent} %)`, experience.trainer_cents],
                  [`Pot Academy (${experience.rule.pole_percent} %)`, experience.pole_cents],
                  [`Pot « ${nomPot} » (${experience.rule.project_percent} %)`, experience.project_cents],
                ] as [string, number][]
              ).map(([libelle, montant]) => (
                <div key={libelle} className="flex items-baseline justify-between gap-4 px-4 py-2.5">
                  <dt className="text-encre-douce">{libelle}</dt>
                  <dd className="m-0 tabular-nums text-encre">{euros(montant)}</dd>
                </div>
              ))}
              <div className="flex items-baseline justify-between gap-4 bg-fond-vide/60 px-4 py-3 font-bold">
                <dt className="text-encre">À facturer par le ou la formateur·rice (part et frais)</dt>
                <dd className="m-0 tabular-nums text-encre">{euros(experience.invoice_cents)}</dd>
              </div>
            </dl>
            {experience.cancelled ? (
              <p className="m-0 text-sm text-texte-discret">Session annulée : les frais engagés sont remboursés en entier, même sans recette (convention, article 6).</p>
            ) : experience.uncovered_cents > 0 ? (
              <p className="m-0 text-sm text-texte-discret">
                {euros(experience.uncovered_cents)} de frais dépassent la recette hors TVA : ils restent à charge du ou de la formateur·rice (convention, article 7).
              </p>
            ) : null}
          </>
        ) : (
          <p className="m-0 text-sm text-encre-douce">Aucune répartition n'est publiée pour la date de cette session : le décompte attend la coordination.</p>
        ))}

      {ferme && c.drift_cents !== 0 && (
        <p className="m-0 text-sm text-ton-attention" data-testid="bilan-ecart">
          Le bilan a {c.drift_cents > 0 ? "augmenté" : "baissé"} de {euros(Math.abs(c.drift_cents))} depuis la clôture. Un admin peut le rouvrir pour recompter.
        </p>
      )}

      {erreur && (
        <p key={erreur.n} ref={alerte} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
          {erreur.texte}
        </p>
      )}

      {ouvert === "close" ? (
        <ConfirmationEnLigne
          testId="confirmer-cloture"
          envoi={close.isPending}
          libelle="Clôturer le bilan"
          texte={texteCloture}
          onConfirmer={cloturer}
          onAnnuler={() => {
            setOuvert(null);
            focusSur("ouvreur");
          }}
        />
      ) : ouvert === "reopen" ? (
        <ConfirmationEnLigne
          testId="confirmer-reouverture"
          danger
          envoi={reopen.isPending}
          libelle="Rouvrir le bilan"
          texte="Rouvrir annule la clôture : les montants redeviennent une estimation et sortent des pots. Continuer ?"
          onConfirmer={rouvrir}
          onAnnuler={() => {
            setOuvert(null);
            focusSur("ouvreur");
          }}
        />
      ) : c.can_close && c.figures ? (
        <div>
          <button type="button" ref={ouvreur} onClick={() => setOuvert("close")} className={`${bouton} bg-encre text-white`}>
            Clôturer le bilan
          </button>
        </div>
      ) : c.can_reopen ? (
        <div>
          <button type="button" ref={ouvreur} onClick={() => setOuvert("reopen")} className={`${bouton} border border-encre/20 bg-white text-encre`}>
            Rouvrir le bilan
          </button>
        </div>
      ) : !ferme && !experience ? (
        <p className="m-0 text-sm text-texte-discret">La clôture revient à un admin du hub ou à qui gère l'Academy ou l'Administratif.</p>
      ) : null}
    </section>
  );
}
