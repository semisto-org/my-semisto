import { useEffect, useRef, useState, type ReactNode } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useClosing, useFinances, type Contribution, type PageFinances } from "../../api/academyFinances";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { button as buttonClass, card as cardClass, focus } from "./AcademyLayout";
import { SessionHeader, AppLink, euros } from "./SessionHeader";
import { SessionThread } from "./Attendances";

// L'onglet « Bilan » d'une session, d'après l'écran v1 `participant_lists/finances` :
// est-ce que la formation rentre dans ses frais ? Les quatre chiffres de tête,
// l'attendu et le reste à encaisser, la contribution au pot commun (ou le
// décompte Semisto Experience) avec sa clôture, puis d'où vient chaque euro :
// inscriptions, autres recettes, dépenses. Aucune saisie : l'Administratif
// garde les gestes, et son lien n'apparaît qu'à qui y a accès.

const sectionTitleClass = "m-0 text-lg font-extrabold text-encre outline-none";
const smallTitleClass = "text-xs font-bold uppercase tracking-[0.08em] text-texte-discret";
const cellClass = "px-4 py-2.5";

const shortDate = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso}T12:00:00Z`));
const longDate = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso}T12:00:00Z`));

// Un solde se lit à sa couleur, mais jamais à elle seule : le signe est dans le montant.
const balanceTint = (cents: number) => (cents > 0 ? "text-encre" : cents < 0 ? "text-ton-erreur" : "text-encre-douce");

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
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6">
      <SessionThread id={id} nom={page.data?.entete.session.nom} page="Bilan" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du bilan…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le bilan.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader entete={page.data.entete} actif="finances" />
          <Summary page={page.data} />
        </>
      )}
    </div>
  );
}

function Summary({ page }: { page: PageFinances }) {
  const [announcement, setAnnouncement] = useState("");
  const s = page.summary;
  const expenseLink = page.record_expense_url && (
    <AppLink url={page.record_expense_url} className={`${buttonClass} border border-encre/20 bg-white text-encre`}>
      Saisir une dépense
    </AppLink>
  );

  return (
    <div className="flex flex-col gap-6">
      <div className="flex flex-col gap-1">
        <h2 className="m-0 text-2xl font-extrabold text-encre">Bilan de la formation</h2>
        <p className="m-0 text-texte-discret">Ce qui est rentré, ce qui reste dû, ce qui a été dépensé, pour cette formation seulement. Recettes, dépenses et solde sont hors TVA.</p>
      </div>
      <p role="status" className="sr-only" data-testid="bilan-annonce">
        {announcement}
      </p>

      {!page.anything ? (
        <>
          <section className={`${cardClass} flex flex-col items-start gap-3 p-6`} data-testid="bilan-vide">
            <h3 className="m-0 text-lg font-extrabold text-encre">Aucun mouvement pour cette formation</h3>
            <p className="m-0 text-encre-douce">Rien n'est encore entré ni sorti : ni inscription encaissée, ni recette, ni dépense rattachée.</p>
            {expenseLink}
          </section>
          {/* La section reste montée après un geste (rouvrir un bilan vide) : le focus a toujours où aller. */}
          {page.contribution && <Closing listId={page.id} c={page.contribution} announce={setAnnouncement} />}
        </>
      ) : (
        <>
          <dl className="m-0 grid gap-px overflow-hidden rounded-2xl border border-encre/10 bg-encre/7 sm:grid-cols-2 lg:grid-cols-4" data-testid="bilan-resume">
            <Figure libelle="Encaissé" montant={s.collected_excl_vat_cents}>
              {s.collected_cents !== s.collected_excl_vat_cents && <span className="block text-sm text-texte-discret">{euros(s.collected_cents)} TVA comprise</span>}
              {s.pending_cents > 0 && <span className="block text-sm text-ton-attention">+ {euros(s.pending_cents)} TVAC en attente</span>}
            </Figure>
            <Figure libelle="Autres recettes" montant={s.other_revenue_excl_vat_cents} />
            <Figure libelle="Dépenses" montant={s.expenses_cents} />
            <Figure libelle="Solde net" montant={s.net_cents} tint={balanceTint(s.net_cents)} />
          </dl>

          {page.contribution && <Closing listId={page.id} c={page.contribution} announce={setAnnouncement} />}

          {s.expected_cents > 0 && (
            <section
              aria-label="Attendu et reste à encaisser"
              className={`flex flex-wrap items-baseline gap-x-8 gap-y-2 rounded-2xl border px-5 py-4 ${s.outstanding_cents > 0 ? "border-ton-attention/20 bg-tuile-ble/50" : "border-encre/10 bg-white"}`}
              data-testid="bilan-attendu"
            >
              <p className="m-0">
                <span className={smallTitleClass}>Attendu</span> <span className="ml-2 text-lg font-bold tabular-nums text-encre">{euros(s.expected_cents)}</span>
              </p>
              <p className="m-0">
                <span className={smallTitleClass}>Reste à encaisser</span>{" "}
                <span className={`ml-2 text-lg font-bold tabular-nums ${s.outstanding_cents > 0 ? "text-ton-attention" : "text-texte-discret"}`}>{euros(s.outstanding_cents)}</span>
              </p>
              {s.discounts_cents > 0 && (
                <p className="m-0">
                  <span className={smallTitleClass}>Codes promo</span> <span className="ml-2 text-lg font-bold tabular-nums text-encre">{euros(s.discounts_cents)}</span>
                </p>
              )}
              <p className="m-0 basis-full text-sm text-texte-discret">
                {euros(s.expected_cents)} engagés par les inscriptions, {euros(s.collected_cents)} encaissés, TVA comprise.
              </p>
            </section>
          )}

          <Table titre="Inscriptions" id="bilan-inscriptions" nombre={page.registrations.length} vide="Aucune inscription payante pour l'instant.">
            {page.registrations.length > 0 && (
              <table className="min-w-full border-collapse text-[15px]">
                <caption className="sr-only">Inscriptions, TVA comprise, les impayés en tête</caption>
                <thead>
                  <tr className="border-b border-encre/10 bg-fond-vide text-left text-xs font-bold uppercase tracking-wide text-texte-discret">
                    <th scope="col" className={`${cellClass} sticky left-0 z-10 bg-fond-vide`}>
                      Participant·e
                    </th>
                    <th scope="col" className={cellClass}>
                      Tarif
                    </th>
                    <th scope="col" className={`${cellClass} text-right`}>
                      Attendu
                    </th>
                    <th scope="col" className={`${cellClass} text-right`}>
                      Encaissé
                    </th>
                    <th scope="col" className={`${cellClass} whitespace-nowrap`}>
                      Dernier paiement
                    </th>
                    <th scope="col" className={`${cellClass} text-right`}>
                      Reste
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {page.registrations.map((r) => (
                    <tr key={r.id} className="border-b border-encre/7 last:border-0" data-testid="bilan-inscription">
                      <th scope="row" className={`${cellClass} sticky left-0 z-10 bg-white text-left font-normal`}>
                        <AppLink url={r.url} className={`inline-flex min-h-11 items-center whitespace-nowrap font-bold text-encre underline-offset-2 hover:underline ${focus}`}>
                          {r.name}
                        </AppLink>
                        {r.status !== "confirmed" && <span className="ml-1.5 whitespace-nowrap rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-encre-douce">{r.status_label}</span>}
                      </th>
                      <td className={`${cellClass} text-encre-douce`}>
                        {r.category}
                        {r.packs.map((p) => (
                          <span key={p} className="ml-1 whitespace-nowrap rounded-full bg-tuile-lavande px-2 py-0.5 text-xs text-encre-douce">
                            {p}
                          </span>
                        ))}
                      </td>
                      <td className={`${cellClass} whitespace-nowrap text-right tabular-nums text-encre`}>{euros(r.expected_cents)}</td>
                      <td className={`${cellClass} whitespace-nowrap text-right tabular-nums text-encre`}>{euros(r.paid_cents)}</td>
                      <td className={`${cellClass} whitespace-nowrap tabular-nums text-texte-discret`}>{r.last_paid_on ? shortDate(r.last_paid_on) : "Aucun"}</td>
                      <td className={`${cellClass} whitespace-nowrap text-right font-bold tabular-nums ${r.outstanding_cents > 0 ? "text-ton-erreur" : "text-texte-discret"}`}>{euros(r.outstanding_cents)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Table>

          <Table titre="Autres recettes" id="bilan-recettes" nombre={page.revenues.length} vide="Aucune autre recette rattachée à cette formation.">
            {page.revenues.length > 0 && (
              <table className="min-w-full border-collapse text-[15px]">
                <caption className="sr-only">Autres recettes, la part hors TVA affectée à cette formation</caption>
                <thead>
                  <tr className="border-b border-encre/10 bg-fond-vide text-left text-xs font-bold uppercase tracking-wide text-texte-discret">
                    <th scope="col" className={cellClass}>
                      Libellé
                    </th>
                    <th scope="col" className={cellClass}>
                      Date
                    </th>
                    <th scope="col" className={`${cellClass} text-right`}>
                      Montant
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {page.revenues.map((r) => (
                    <tr key={r.id} className="border-b border-encre/7 last:border-0" data-testid="bilan-recette">
                      <th scope="row" className={`${cellClass} min-w-40 text-left font-bold text-encre`}>
                        {r.name}
                      </th>
                      <td className={`${cellClass} whitespace-nowrap tabular-nums text-texte-discret`}>{r.date ? shortDate(r.date) : "Sans date"}</td>
                      <td className={`${cellClass} whitespace-nowrap text-right tabular-nums text-encre`}>{euros(r.amount_cents)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Table>

          <Table titre="Dépenses" id="bilan-depenses" nombre={page.expenses.length} vide="Aucune dépense rattachée à cette formation." action={expenseLink}>
            {page.expenses.length > 0 && (
              <table className="min-w-full border-collapse text-[15px]">
                <caption className="sr-only">Dépenses, la part hors TVA affectée à cette formation</caption>
                <thead>
                  <tr className="border-b border-encre/10 bg-fond-vide text-left text-xs font-bold uppercase tracking-wide text-texte-discret">
                    <th scope="col" className={cellClass}>
                      Libellé
                    </th>
                    <th scope="col" className={cellClass}>
                      Date
                    </th>
                    <th scope="col" className={cellClass}>
                      Catégorie
                    </th>
                    <th scope="col" className={`${cellClass} text-right`}>
                      Part affectée
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {page.expenses.map((e) => (
                    <tr key={e.id} className="border-b border-encre/7 last:border-0" data-testid="bilan-depense">
                      <th scope="row" className={`${cellClass} min-w-40 text-left font-bold text-encre`}>
                        {e.name}
                      </th>
                      <td className={`${cellClass} whitespace-nowrap tabular-nums text-texte-discret`}>{e.date ? shortDate(e.date) : "Sans date"}</td>
                      <td className={`${cellClass} text-encre-douce`}>{e.category ?? "Sans catégorie"}</td>
                      <td className={`${cellClass} whitespace-nowrap text-right`}>
                        <span className="font-bold tabular-nums text-encre">{euros(e.amount_cents)}</span>
                        {e.total_excl_vat_cents !== null && <span className="block text-xs text-texte-discret">part de {euros(e.total_excl_vat_cents)}</span>}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Table>

          <p className="m-0 text-sm text-texte-discret">
            Recettes, dépenses et solde sont hors TVA ; ce que les participant·es doivent et paient (Attendu, Encaissé et Reste par personne) est TVA comprise. Recettes : inscriptions encaissées et recettes de l'Administratif rattachées à cette formation. Dépenses : la part affectée de chaque dépense de l'Administratif. Les montants se
            saisissent dans l'Administratif.
          </p>
        </>
      )}
    </div>
  );
}

function Figure({ libelle: label, montant: amount, tint = "text-encre", children }: { libelle: string; montant: number; tint?: string; children?: ReactNode }) {
  return (
    <div className="flex flex-col gap-1 bg-white px-5 py-4">
      <dt className={smallTitleClass}>{label}</dt>
      <dd className={`m-0 text-2xl font-extrabold tabular-nums ${tint}`}>{euros(amount)}</dd>
      {children && <dd className="m-0">{children}</dd>}
    </div>
  );
}

// Un tableau qui défile DANS son cadre (la page ne défile jamais de côté),
// atteignable au clavier, avec son titre et son nombre de lignes.
function Table({ titre: title, id, nombre: number, vide: empty, action, children }: { titre: string; id: string; nombre: number; vide: string; action?: ReactNode; children: ReactNode }) {
  return (
    <section aria-labelledby={`${id}-titre`} className="flex flex-col gap-3" data-testid={id}>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h3 id={`${id}-titre`} className={sectionTitleClass}>
          {title} <span className="font-semibold text-texte-discret">({number})</span>
        </h3>
        {action}
      </div>
      {number > 0 ? (
        <div role="region" aria-labelledby={`${id}-titre`} tabIndex={0} className={`overflow-x-auto rounded-2xl border border-encre/10 bg-white ${focus}`}>
          {children}
        </div>
      ) : (
        <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">{empty}</p>
      )}
    </section>
  );
}

// ── La contribution (ou le décompte Experience) et sa clôture ──────────────
function Closing({ listId, c, announce }: { listId: number; c: Contribution; announce: (t: string) => void }) {
  const { close, reopen } = useClosing(listId);
  const [open, setOpen] = useState<"close" | "reopen" | null>(null);
  const [error, setError] = useState<{ texte: string; n: number } | null>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const opener = useRef<HTMLButtonElement>(null);
  // Le focus part après le rendu qui a changé le bouton : le titre après un geste réussi, l'alerte après un refus,
  // le bouton qui l'avait ouverte quand on annule la confirmation.
  type Target = "titre" | "alerte" | "ouvreur";
  const [aim, setAim] = useState<{ cible: Target; n: number } | null>(null);
  useEffect(() => {
    if (aim) ({ titre: title.current, alerte: alert.current, ouvreur: opener.current ?? title.current })[aim.cible]?.focus();
  }, [aim]);
  const focusOn = (target: Target) => setAim((v) => ({ cible: target, n: (v?.n ?? 0) + 1 }));
  const inProgress = close.isPending || reopen.isPending;
  const closed = c.status === "closed";
  const experience = c.kind === "experience" ? c.experience : undefined;
  const pole = c.pole;
  const poleName = pole ? `pot ${pole.label}` : "pot du pôle";
  const potName = experience?.pot_name ?? "sans projet";

  const refusal = (x: unknown) => {
    setOpen(null);
    setError((e) => ({ texte: closingErrorText(x), n: (e?.n ?? 0) + 1 }));
    focusOn("alerte");
  };

  const closeYear = () => {
    if (inProgress || !c.figures) return;
    announce("");
    close.mutate(c.figures, {
      onSuccess: () => {
        setOpen(null);
        setError(null);
        announce("Bilan clôturé : la contribution est comptée dans les pots.");
        focusOn("titre");
      },
      onError: refusal,
    });
  };
  const reopenIt = () => {
    if (inProgress) return;
    announce("");
    reopen.mutate(undefined, {
      onSuccess: () => {
        setOpen(null);
        setError(null);
        announce("Bilan rouvert : la contribution sort des pots jusqu'à la prochaine clôture.");
        focusOn("titre");
      },
      onError: refusal,
    });
  };

  const closingText = experience
    ? `Clôturer fige le décompte : ${euros(experience.trainer_cents)} au ou à la formateur·rice, ${euros(experience.pole_cents)} au pot Academy, ${euros(experience.project_cents)} au pot du projet. Continuer ?`
    : `Clôturer fige le partage : ${euros(pole?.common_pot_cents ?? 0)} au pot commun, ${euros(pole?.pole_pot_cents ?? 0)} au ${poleName}. Toutes les dépenses sont-elles saisies ?`;

  return (
    <section
      aria-labelledby="bilan-contribution-titre"
      className={`flex flex-col gap-3 rounded-2xl border px-5 py-4 ${closed ? "border-ton-succes/20 bg-tuile-pousse/40" : "border-encre/10 bg-white"}`}
      data-testid="bilan-contribution"
      data-status={c.status}
    >
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <h3 id="bilan-contribution-titre" ref={title} tabIndex={-1} className={sectionTitleClass}>
          {experience ? "Décompte Semisto Experience" : "Contribution au pot commun"}
        </h3>
        <p className={`m-0 text-sm font-semibold ${closed ? "text-ton-succes" : "text-ton-attention"}`} data-testid="bilan-etat">
          {closed && c.closed_on ? `Bilan clôturé le ${longDate(c.closed_on)}${c.closed_by ? ` par ${c.closed_by}` : ""}` : "Estimation : le bilan est encore ouvert"}
        </p>
      </div>

      {pole && (
        <>
          <p className="m-0 text-sm text-encre-douce">
            {pole.rate_percent} % du bénéfice net au pot commun de Semisto, {pole.pole_rate_percent} % au {poleName}.
          </p>
          <dl className="m-0 grid gap-px overflow-hidden rounded-xl border border-encre/10 bg-encre/7 sm:grid-cols-3">
            <Figure libelle="Bénéfice net" montant={c.net_cents} tint={balanceTint(c.net_cents)} />
            <Figure libelle={`Pot commun (${pole.rate_percent} %)`} montant={pole.common_pot_cents} />
            <Figure libelle={`Pot ${pole.label} (${pole.pole_rate_percent} %)`} montant={pole.pole_pot_cents} tint={balanceTint(pole.pole_pot_cents)} />
          </dl>
          {c.net_cents < 0 && <p className="m-0 text-sm text-encre-douce">Pas de bénéfice : rien au pot commun, la perte reste à charge du {poleName}.</p>}
        </>
      )}

      {experience &&
        (experience.rule ? (
          <>
            <p className="m-0 text-sm text-encre-douce">
              Répartition du {longDate(experience.rule.effective_from)} : {experience.rule.trainer_percent} % au ou à la formateur·rice, {experience.rule.pole_percent} % au pot Academy,{" "}
              {experience.rule.project_percent} % au pot « {potName} ». Rien au pot commun.
            </p>
            <dl className="m-0 flex flex-col divide-y divide-encre/7 rounded-xl border border-encre/10 bg-white text-[15px]" data-testid="bilan-decompte">
              {(
                [
                  ["Recette hors TVA", experience.revenue_cents],
                  ["Frais remboursés au ou à la formateur·rice", -experience.reimbursed_cents],
                  ["Bénéfice net", experience.net_cents],
                  [`Part du ou de la formateur·rice (${experience.rule.trainer_percent} %)`, experience.trainer_cents],
                  [`Pot Academy (${experience.rule.pole_percent} %)`, experience.pole_cents],
                  [`Pot « ${potName} » (${experience.rule.project_percent} %)`, experience.project_cents],
                ] as [string, number][]
              ).map(([label, amount]) => (
                <div key={label} className="flex items-baseline justify-between gap-4 px-4 py-2.5">
                  <dt className="text-encre-douce">{label}</dt>
                  <dd className="m-0 tabular-nums text-encre">{euros(amount)}</dd>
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

      {closed && c.drift_cents !== 0 && (
        <p className="m-0 text-sm text-ton-attention" data-testid="bilan-ecart">
          Le bilan a {c.drift_cents > 0 ? "augmenté" : "baissé"} de {euros(Math.abs(c.drift_cents))} depuis la clôture. Un admin peut le rouvrir pour recompter.
        </p>
      )}

      {error && (
        <p key={error.n} ref={alert} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
          {error.texte}
        </p>
      )}

      {open === "close" ? (
        <ConfirmationOnline
          testId="confirmer-cloture"
          envoi={close.isPending}
          libelle="Clôturer le bilan"
          texte={closingText}
          onConfirm={closeYear}
          onCancel={() => {
            setOpen(null);
            focusOn("ouvreur");
          }}
        />
      ) : open === "reopen" ? (
        <ConfirmationOnline
          testId="confirmer-reouverture"
          danger
          envoi={reopen.isPending}
          libelle="Rouvrir le bilan"
          texte="Rouvrir annule la clôture : les montants redeviennent une estimation et sortent des pots. Continuer ?"
          onConfirm={reopenIt}
          onCancel={() => {
            setOpen(null);
            focusOn("ouvreur");
          }}
        />
      ) : c.can_close && c.figures ? (
        <div>
          <button type="button" ref={opener} onClick={() => setOpen("close")} className={`${buttonClass} bg-encre text-white`}>
            Clôturer le bilan
          </button>
        </div>
      ) : c.can_reopen ? (
        <div>
          <button type="button" ref={opener} onClick={() => setOpen("reopen")} className={`${buttonClass} border border-encre/20 bg-white text-encre`}>
            Rouvrir le bilan
          </button>
        </div>
      ) : !closed && !experience ? (
        <p className="m-0 text-sm text-texte-discret">La clôture revient à un admin du hub ou à qui gère l'Academy ou l'Administratif.</p>
      ) : null}
    </section>
  );
}
