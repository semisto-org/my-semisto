module Academio
  # LE BILAN FINANCIER D'UNE FORMATION — et il n'en existe qu'un (#1017, ISC-854).
  #
  # Ce rapport est extrait de `Academio::FinancialReport`, qui le calculait pour
  # toutes les activités du hub à la fois. Deux surfaces le lisent maintenant :
  #   • la LENTILLE (`Academio::FinancesController`), qui en construit une ligne
  #     par activité ;
  #   • l'OUTIL « Formation » (`ParticipantLists::FinancesController`), la
  #     sous-page « Bilan » d'UNE activité, ouverte à tout membre du projet SANS
  #     grant `academio` ni `administratio` — parce qu'un coordinateur doit
  #     savoir dans sa fonction si SA formation est rentable.
  #
  # Deux implémentations dériveraient : la première dépense ventilée sur deux
  # projets suffirait à faire dire deux chiffres différents au même euro. D'où
  # cette classe, et le test d'égalité qui la garde (`training_finances_web_test`).
  #
  # LES DÉFINITIONS, inchangées :
  #   • recettes d'inscriptions = paiements `paid` des participants dont le
  #     recording est ACTIF dans l'activité (tous statuts d'inscription : un
  #     désistement qui a payé a bien fait entrer de l'argent) ;
  #   • LE SOLDE NET SE CALCULE HORS TVA DES DEUX CÔTÉS (2026-12-24, Michael) :
  #     les dépenses sont HT, les recettes le deviennent (`*_excl_vat_cents`). Les
  #     inscriptions sont des prix TVAC, ramenés au taux de la session ; une
  #     session à 0 % (les anciennes) garde son montant. L'encaissé, l'attendu et
  #     le reste à encaisser restent TVAC : c'est ce que les gens paient ;
  #   • autres recettes = `Revenue` du hub rattachées au projet, en TTC, SAUF
  #     les recettes d'inscriptions (`registration_income`) — déjà en inscriptions ;
  #   • dépenses = `ExpenseAllocation` par projet, montant HT AFFECTÉ — une
  #     dépense partagée ne pèse que sa part. Une dépense PRÉVUE (`planned`) n'est
  #     pas encore dépensée : elle se lit dans le budget, jamais ici ;
  #   • attendu = `ExpectedRevenue` (tarifs + packs des inscrits) ;
  #   • reste à encaisser = attendu − encaissé, JAMAIS négatif : un trop-perçu
  #     n'est pas un reste à encaisser, c'est un autre problème ;
  #   • réductions = Σ des `discount_cents` (codes promo, 2026-10-07) des mêmes
  #     inscrits — déjà retirées de l'attendu, montrées pour qu'on sache ce
  #     qu'un code a coûté.
  #
  # LE COÛT DES REQUÊTES est la raison du constructeur de lot : la lentille en
  # affiche quinze, et quinze rapports construits un par un feraient soixante
  # requêtes. `for_activities` agrège en une passe et distribue ; `for` est le
  # cas à une activité. Les DÉTAILS (les trois tableaux) sont paresseux : la
  # lentille n'en demande aucun.
  class ActivityFinancialReport
    attr_reader :activity, :registrations_cents, :pending_cents, :other_revenue_cents,
                :other_revenue_excl_vat_cents, :expenses_cents, :expected_cents, :discounts_cents

    # Les rapports de plusieurs activités du même hub, en une passe.
    def self.for_activities(hub, activities)
      activities = Array(activities)
      ids = activities.map(&:id)
      paid     = payments_by_activity(ids, "paid")
      pending  = payments_by_activity(ids, "pending")
      other    = Hash.new(0)
      other_ht = Hash.new(0)
      revenue_allocations(hub, ids).each do |a|
        other[a.project_id] += a.amount_incl_vat_cents
        other_ht[a.project_id] += a.amount_cents.to_i
      end
      expenses = expense_allocations(hub, ids).group(:project_id).sum(:amount_cents)
      expected = ExpectedRevenue.new(hub, ids).by_activity
      discounts = discounts_by_activity(ids)

      reports = activities.map do |a|
        new(a, registrations_cents: paid[a.id].to_i, pending_cents: pending[a.id].to_i,
               other_revenue_cents: other[a.id].to_i, other_revenue_excl_vat_cents: other_ht[a.id].to_i,
               expenses_cents: expenses[a.id].to_i,
               expected_cents: expected[a.id].to_i, discounts_cents: discounts[a.id].to_i)
      end
      # La contribution au pot commun (2026-10-07), lue sur le MÊME net que
      # l'écran — en une passe elle aussi.
      contributions = PoleContribution.for_projects(hub, reports.to_h { |r| [ r.activity, r.net_cents ] })
      reports.each { |r| r.contribution = contributions[r.activity.id] }
      reports
    end

    # { activity_id => cents } des réductions accordées par code promo aux inscrits.
    def self.discounts_by_activity(activity_ids)
      return {} if activity_ids.empty?
      Participant.joins(:recording)
                 .where(recordings: { bucket_id: activity_ids, status: "active" })
                 .where.not(recordings: { bucket_id: Project.academy_cancelled.select(:id) })
                 .where(status: ExpectedRevenue::ENROLLED_STATUSES)
                 .where.not(promo_code_id: nil)
                 .group("recordings.bucket_id").sum(:discount_cents)
    end
    private_class_method :discounts_by_activity

    def self.for(activity) = for_activities(activity.hub, [ activity ]).first

    # { activity_id => cents } des paiements d'un statut, via participant → recording.
    def self.payments_by_activity(activity_ids, status)
      return {} if activity_ids.empty?
      Payment.where(status: status)
             .joins(participant: :recording)
             .where(recordings: { bucket_id: activity_ids, status: "active" })
             .group("recordings.bucket_id").sum(:amount_cents)
    end
    private_class_method :payments_by_activity

    def initialize(activity, registrations_cents:, pending_cents:, other_revenue_cents:,
                   other_revenue_excl_vat_cents:, expenses_cents:, expected_cents:, discounts_cents: 0)
      @activity = activity
      @registrations_cents  = registrations_cents
      @pending_cents       = pending_cents
      @other_revenue_cents = other_revenue_cents
      @other_revenue_excl_vat_cents = other_revenue_excl_vat_cents
      @expenses_cents      = expenses_cents
      @expected_cents      = expected_cents
      @discounts_cents     = discounts_cents
    end

    def hub = @activity.hub

    # Le taux ENREGISTRÉ sur la session, sans repli : une ancienne session à 0 %
    # n'a pas facturé de TVA (même lecture que `Experience::Statement`).
    def vat_rate = activity.vat_rate.to_d

    # Un montant TVAC payé pour une inscription, ramené hors TVA.
    def excl_vat(cents) = VatSplit.from_gross(cents, vat_rate).first

    def registrations_excl_vat_cents = excl_vat(registrations_cents)
    def revenue_excl_vat_cents = registrations_excl_vat_cents + other_revenue_excl_vat_cents

    def net_cents = revenue_excl_vat_cents - expenses_cents

    # LA CONTRIBUTION AU POT COMMUN (2026-10-07) — `PoleContribution` : hors
    # règle, ouverte (estimation) ou clôturée (figée).
    attr_writer :contribution
    def contribution = @contribution ||= PoleContribution.for(activity, net_cents: net_cents)

    # Voir plus haut : jamais négatif.
    def outstanding_cents = [ expected_cents - registrations_cents, 0 ].max

    # DE L'ARGENT A-T-IL CIRCULÉ ? — c'est ce qui décide d'afficher les TABLEAUX.
    # Ne PAS y mêler le reste à encaisser : il porte sa propre ligne, et les
    # confondre ramènerait les cellules à « 0,00 € » qui simulent de la donnée.
    def any? = registrations_cents.positive? || other_revenue_cents.positive? || expenses_cents.positive?

    # Y a-t-il QUELQUE CHOSE à montrer ? (de l'argent qui a circulé, OU qui reste dû).
    # Gouverne l'état vide, pas les tableaux.
    def anything? = any? || outstanding_cents.positive?

    # La forme servie par l'API (`/api/v1/academio/activities/:id`) — les mêmes
    # chiffres que l'écran, par construction.
    def to_h
      {
        registrations_cents: registrations_cents, pending_cents: pending_cents,
        other_revenue_cents: other_revenue_cents,
        registrations_excl_vat_cents: registrations_excl_vat_cents,
        other_revenue_excl_vat_cents: other_revenue_excl_vat_cents,
        vat_rate: vat_rate.to_f, expenses_cents: expenses_cents,
        net_cents: net_cents, expected_cents: expected_cents,
        outstanding_cents: outstanding_cents, discounts_cents: discounts_cents,
        contribution: contribution.to_h
      }
    end

    # ── LES DÉTAILS — paresseux, lus par la seule sous-page ────────────────────

    # LES INSCRIPTIONS, ligne à ligne : qui doit quoi, qui a payé quoi et quand.
    # Les IMPAYÉS EN TÊTE — c'est la seule ligne actionnable du tableau.
    #
    # L'attendu ne compte que pour les INSCRITS (registered|confirmed), comme
    # `ExpectedRevenue` ; l'encaissé compte pour tout le monde, comme l'en-tête.
    # Les deux sommes de ce tableau retombent donc exactement sur les deux
    # chiffres de tête — c'est ce que vérifie la probe.
    def registration_rows
      @registration_rows ||= participant_recordings.map do |rec|
        pa = rec.recordable
        expected = ExpectedRevenue::ENROLLED_STATUSES.include?(pa.status) ? pa.expected_cents : 0
        settled  = pa.payments.select { |p| p.status == "paid" }
        paid     = settled.sum(&:amount_cents)
        { recording: rec, participant: pa, expected_cents: expected, paid_cents: paid,
          outstanding_cents: [ expected - paid, 0 ].max,
          last_paid_at: settled.filter_map { |p| p.paid_at || p.created_at }.max }
      end.sort_by { |r| [ -r[:outstanding_cents], r[:participant].contact.display_name.to_s.downcase ] }
    end

    # LES AUTRES RECETTES rattachées à l'activité (subsides, ventes, refacturations),
    # par VENTILATION comme les dépenses : une recette partagée entre deux projets
    # ne pèse ici que sa part hors TVA, comme dans le total.
    def revenue_rows
      @revenue_rows ||= self.class.revenue_allocations(hub, [ @activity.id ])
                            .order(Arel.sql("COALESCE(revenues.received_at, revenues.date) DESC NULLS LAST, revenues.id DESC")).to_a
    end

    # Une recette d'INSCRIPTIONS (`registration_income` : posé par l'encaissement
    # d'une inscription, par `StripeLedger`, ou par la reprise des recettes
    # legacy) n'est PAS une « autre recette » : ses paiements comptent déjà en
    # inscriptions. La compter aussi ici, c'était compter deux fois chaque
    # inscription — 54 800 € sur le CFC 2025-2026 (2026-10-07).
    def self.revenue_allocations(hub, project_ids)
      RevenueAllocation.joins(:revenue)
                       .where(revenues: { hub_id: hub.id, registration_income: false }, project_id: project_ids)
                       .preload(:revenue)
    end

    # LES DÉPENSES, par VENTILATION : la part HT affectée à cette formation, pas
    # le total de la pièce. Une facture de 600 € partagée entre trois formations
    # ne pèse ici que ses 200 € — et la vue le dit (« part de 600,00 € »).
    def expense_rows
      @expense_rows ||= self.class.expense_allocations(hub, @activity.id)
                                         .order(Arel.sql("expenses.invoice_date DESC NULLS LAST, expenses.id DESC"))
                                         .preload(expense: :allocations).to_a
    end

    # Les parts de dépenses RÉELLES de ces projets : tout sauf les dépenses prévues.
    def self.expense_allocations(hub, project_ids)
      ExpenseAllocation.joins(:expense)
                       .where(expenses: { hub_id: hub.id }, project_id: project_ids)
                       .where.not(expenses: { status: "planned" })
    end

    private

    def participant_recordings
      Recording.active.where(recordable_type: "Participant", bucket_id: @activity.id)
               .includes(recordable: [ :contact, :participant_category, :payments,
                                       { registration_packs: :training_pack } ]).to_a
    end
  end
end
