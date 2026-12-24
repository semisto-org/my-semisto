module Experience
  # Semisto Experience (2026-10-08) — LE DÉCOMPTE d'une session Experience, tel
  # que la convention le définit (articles 7 et 8) :
  #
  #   recette HTVA      = encaissé (inscriptions payées + autres recettes de la
  #                       session) hors TVA — les codes promo l'ont déjà réduite,
  #                       les remboursements l'ont annulée ;
  #   frais remboursés  = les frais du formateur, plafonnés à la recette HTVA —
  #                       SAUF si la session est annulée : ils sont alors
  #                       remboursés en entier ;
  #   bénéfice net      = recette HTVA − frais remboursés (jamais négatif) ;
  #   parts             = la répartition en vigueur à la date de la session :
  #                       formateur / pot Academy / pot du projet ;
  #   à facturer        = part du formateur + frais remboursés.
  #
  # Les frais Stripe sont à charge de Semisto : ils ne sont pas déduits.
  # Clôturé (`ContributionClosing`), le décompte lit les montants FIGÉS.
  class Statement
    attr_reader :proposal, :activity, :slot

    def self.for_project(project)
      proposal = ExperienceProposal.includes(:experience_slot, experience_trainer: :contact)
                                   .find_by(status: "selected", project_id: project.id)
      proposal && new(proposal)
    end

    def initialize(proposal, closing: :unset)
      @proposal = proposal
      @activity = proposal.project
      @slot = proposal.experience_slot
      @closing = closing
    end

    def hub = activity.hub
    def closing = @closing == :unset ? (@closing = ContributionClosing.find_by(project_id: activity.id)) : @closing
    def closed? = closing.present? && closing.experience?
    def cancelled? = proposal.cancelled?

    def rule = closed? ? closing.experience_share_rule : (@rule ||= ExperienceShareRule.in_force_on(hub, slot.date))
    def applicable? = rule.present?

    def revenue_incl_vat_cents
      @revenue_incl_vat_cents ||= begin
        paid = Payment.where(status: "paid").joins(participant: :recording)
                      .where(recordings: { bucket_id: activity.id, status: "active" }).sum(:amount_cents)
        other = Academio::ActivityFinancialReport.revenue_allocations(hub, [ activity.id ]).sum(&:amount_incl_vat_cents)
        paid + other
      end
    end

    def vat_rate = activity.vat_rate.to_d

    def revenue_cents = (revenue_incl_vat_cents / (1 + vat_rate / 100)).round.to_i

    def trainer_expenses = Expense.where(experience_trainer_id: proposal.experience_trainer_id, project_id: activity.id).where.not(status: "planned")
    def expenses_cents = @expenses_cents ||= trainer_expenses.sum(:total_incl_vat_cents)

    def reimbursed_cents
      return closing.reimbursed_expenses_cents if closed?

      cancelled? ? expenses_cents : [ expenses_cents, revenue_cents ].min
    end

    # Le surplus de frais au-delà de la recette, qui reste à charge du formateur.
    def uncovered_expenses_cents = closed? ? 0 : [ expenses_cents - reimbursed_cents, 0 ].max

    def net_cents = closed? ? closing.net_cents : [ revenue_cents - reimbursed_cents, 0 ].max

    def shares
      return [ closing.trainer_cents, closing.pole_pot_cents, closing.project_pot_cents ] if closed?
      return [ 0, 0, 0 ] unless rule

      rule.split(net_cents)
    end

    def trainer_cents = shares[0]
    def pole_cents = shares[1]
    def project_cents = shares[2]
    def pot_project = closed? ? closing.pot_project : rule&.pot_project

    def invoice_cents = trainer_cents + reimbursed_cents

    # LA RENTABILITÉ à l'avance (Michael, 2026-10-13) : ce que la session
    # rapporterait avec `count` inscrits au prix de la proposition. Les frais
    # retenus sont les plus élevés entre les frais prévus et ceux déjà saisis,
    # plafonnés à la recette comme au décompte. Une estimation : les codes
    # promo et les remises la diminuent.
    Projection = Struct.new(:count, :revenue_cents, :costs_cents, :trainer_cents, keyword_init: true)

    def projection(count)
      revenue = (count.to_i * proposal.price_cents.to_i / (1 + vat_rate / 100)).round.to_i
      costs = [ [ proposal.planned_costs_cents, expenses_cents ].max, revenue ].min
      trainer = rule ? rule.split(revenue - costs)[0] : 0
      Projection.new(count: count.to_i, revenue_cents: revenue, costs_cents: costs, trainer_cents: trainer)
    end

    # Les trois cas montrés au formateur : aujourd'hui, au minimum, complet.
    def projections(registered)
      { now: registered, min: proposal.min_participants, max: proposal.max_participants }
        .compact.transform_values { |n| projection(n) }
    end

    # Ce que le bilan a bougé depuis la clôture.
    def drift_cents
      return 0 unless closed?

      fresh = self.class.new(proposal, closing: nil)
      fresh.net_cents - closing.net_cents
    end

    def to_h
      {
        revenue_incl_vat_cents: revenue_incl_vat_cents, revenue_cents: revenue_cents,
        expenses_cents: expenses_cents, reimbursed_cents: reimbursed_cents, net_cents: net_cents,
        trainer_percent: rule&.trainer_percent, pole_percent: rule&.pole_percent, project_percent: rule&.project_percent,
        trainer_cents: trainer_cents, pole_cents: pole_cents, project_cents: project_cents,
        pot_project: pot_project&.name, invoice_cents: invoice_cents, cancelled: cancelled?,
        status: closed? ? "closed" : "open"
      }
    end
  end
end
