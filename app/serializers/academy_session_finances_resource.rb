# v2 : l'onglet « Bilan » d'une session Academy
# (`GET /api/v1/my/academy/sessions/:id/finances`), lu comme l'écran v1
# `participant_lists/finances#show` depuis `Academio::ActivityFinancialReport` :
# les quatre chiffres de tête, l'attendu et le reste à encaisser, la contribution
# au pot commun (ou le décompte Semisto Experience) avec la clôture, puis les
# inscriptions, les autres recettes et les dépenses de la formation.
#
# LECTURE PURE, comme la v1 : les chiffres viennent du rapport, jamais d'un
# calcul refait ici. Le seul geste est clôturer ou rouvrir le bilan, offert à
# qui le modèle l'autorise (`PoleContribution#closable_by?`/`reopenable_by?`).
class AcademySessionFinancesResource
  class << self
    def call(page_session, report, user:, hub:, writable:)
      list = page_session.list
      {
        academy_session_finances: {
          id: list.id,
          entete: {
            session: AcademySessionResource.session(page_session),
            onglets: AcademySessionResource.onglets(page_session, false),
            reglages: "/app/academy/sessions/#{list.id}/settings"
          },
          anything: report.anything?,
          summary: {
            collected_cents: report.inscriptions_cents, pending_cents: report.pending_cents,
            # Hors TVA, comme les dépenses : ce que compare le solde net.
            collected_excl_vat_cents: report.inscriptions_excl_vat_cents,
            other_revenue_excl_vat_cents: report.other_revenue_excl_vat_cents, vat_rate: report.vat_rate.to_f,
            other_revenue_cents: report.other_revenue_cents, expenses_cents: report.expenses_cents,
            net_cents: report.net_cents, expected_cents: report.expected_cents,
            outstanding_cents: report.outstanding_cents, discounts_cents: report.discounts_cents
          },
          contribution: contribution(report.contribution, user, hub, writable),
          registrations: report.registration_rows.map { |row| registration(row, list) },
          revenues: report.revenue_rows.map { |a| revenue(a) },
          expenses: report.expense_rows.map { |a| expense(a) },
          # Saisir une dépense : l'Administratif v2, pour qui porte son grant.
          record_expense_url: user&.granted?("administratio", hub: hub) ? "/app/administration/expenses?piece=nouvelle" : nil
        }
      }
    end

    # nil hors règle (activité commencée avant la date d'effet, pôle sans règle) :
    # un « 0 € au pot commun » laisserait croire à une décision que personne n'a prise.
    # Une session Semisto Experience montre son décompte même sans répartition
    # publiée (la v1 le dit : « le décompte attend la coordination »).
    def contribution(c, user, hub, writable)
      return nil unless c.applicable? || c.experience?

      closing = c.closing
      base = {
        kind: c.experience? ? "experience" : "pole",
        status: c.closed? ? "closed" : "open",
        closed_on: closing&.closed_at&.in_time_zone&.to_date&.iso8601,
        closed_by: closing&.closed_by&.display_name,
        net_cents: c.basis_net_cents,
        drift_cents: c.closed? ? c.drift_cents : 0,
        # Le droit du modèle ET l'écriture sur le projet : un grant ne suffit pas à
        # qui ne fait que lire la session (le geste répondrait 403 `read_only_project`).
        can_close: writable && c.closable_by?(user, hub),
        # Ce que la clôture fige, à renvoyer tel quel à POST /participant_lists/{id}/finance_closing.
        figures: c.applicable? && !c.closed? ? figures(c) : nil,
        can_reopen: writable && c.reopenable_by?(user, hub)
      }
      return base.merge(experience: experience(c.statement)) if c.experience?

      base.merge(pole: {
        label: c.pole&.label || I18n.t("training.finances.contribution.pole_fallback"),
        rate_percent: c.rate_percent, pole_rate_percent: c.pole_rate_percent,
        common_pot_cents: c.common_pot_cents, pole_pot_cents: c.pole_pot_cents
      })
    end

    # Les montants que la clôture fige, tels que l'écran les montre.
    def figures(c)
      if c.experience?
        s = c.statement
        { "net_cents" => s.net_cents, "trainer_cents" => s.trainer_cents, "pole_cents" => s.pole_cents, "project_cents" => s.project_cents }
      else
        { "net_cents" => c.basis_net_cents, "common_pot_cents" => c.common_pot_cents, "pole_pot_cents" => c.pole_pot_cents }
      end
    end

    def experience(s)
      rule = s.rule
      {
        rule: rule && { effective_from: rule.effective_from.iso8601, trainer_percent: rule.trainer_percent,
                        pole_percent: rule.pole_percent, project_percent: rule.project_percent },
        pot_name: s.pot_project&.name,
        revenue_cents: s.revenue_cents, reimbursed_cents: s.reimbursed_cents, net_cents: s.net_cents,
        trainer_cents: s.trainer_cents, pole_cents: s.pole_cents, project_cents: s.project_cents,
        invoice_cents: s.invoice_cents, cancelled: s.cancelled? ? true : false,
        uncovered_cents: s.uncovered_expenses_cents
      }
    end

    def registration(row, list)
      pa = row[:participant]
      rec = row[:recording]
      {
        id: rec.id,
        name: pa.contact.display_name,
        url: "/app/academy/sessions/#{list.id}/registrations/#{rec.id}",
        status: pa.status,
        status_label: I18n.t("academio.participant_status.#{pa.status}", default: pa.status.to_s.humanize),
        category: pa.participant_category&.label,
        packs: pa.registration_packs.map { |rp| rp.training_pack.name },
        expected_cents: row[:expected_cents], paid_cents: row[:paid_cents],
        last_paid_on: row[:last_paid_at]&.in_time_zone&.to_date&.iso8601,
        outstanding_cents: row[:outstanding_cents]
      }
    end

    def revenue(allocation)
      rev = allocation.revenue
      { id: allocation.id, name: rev.name, date: (rev.received_at || rev.date)&.to_date&.iso8601, amount_cents: allocation.amount_cents.to_i }
    end

    # Une dépense partagée entre plusieurs projets ne pèse que sa part, et la
    # ligne dit le total de la pièce (`total_excl_vat_cents`), comme la v1.
    def expense(allocation)
      ex = allocation.expense
      { id: allocation.id, name: ex.name, date: ex.invoice_date&.iso8601, category: ex.category.presence,
        amount_cents: allocation.amount_cents, total_excl_vat_cents: ex.allocations.size > 1 ? ex.amount_excl_vat_cents : nil }
    end
  end
end
