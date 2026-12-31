module Academio
  # Bilan financier des activités de formation d'un hub : rentabilité PAR ACTIVITÉ et
  # PAR TYPE. Recettes = paiements d'inscription encaissés (Payment `paid`) + recettes
  # Administratio rattachées à l'activité ; dépenses = dépenses Administratio rattachées.
  # Recettes et dépenses se comparent HORS TVA (2026-12-24) ; l'encaissé, l'attendu et le
  # reste à encaisser restent TVA comprise : c'est ce que les participant·es paient.
  # Le pont Academio ↔ Administratio passe par `Expense/Revenue#project_id` (l'activité).
  class FinancialReport
    def initialize(hub)
      @hub = hub
    end

    def activities
      @activities ||= @hub.projects.active.where(kind: "academy", is_template: false)
                          .includes(:training_type, tools: :root_recording) # ISC-840
                          .order(:name).to_a
    end

    # LES RAPPORTS PAR ACTIVITÉ — la définition unique du calcul (#1017).
    # Elle vivait ici, elle vit maintenant dans `ActivityFinancialReport`, que la
    # sous-page « Bilan » de l'outil Formation lit pour UNE activité. Deux
    # implémentations diraient deux chiffres pour le même euro dès la première
    # dépense ventilée sur deux projets.
    def reports
      @reports ||= ActivityFinancialReport.for_activities(@hub, activities)
    end

    # Une ligne par activité : recettes inscriptions (encaissé) + en attente, autres
    # recettes rattachées, dépenses rattachées, solde net.
    def rows
      @rows ||= reports.map do |r|
        {
          activity: r.activity, registrations_cents: r.registrations_cents,
          pending_cents: r.pending_cents, other_revenue_cents: r.other_revenue_cents,
          registrations_excl_vat_cents: r.registrations_excl_vat_cents,
          other_revenue_excl_vat_cents: r.other_revenue_excl_vat_cents,
          expenses_cents: r.expenses_cents, net_cents: r.net_cents,
          contribution: r.contribution
        }
      end
    end

    # What each season leaves to pay a coordinator (2026-12-30).
    def coordination_envelope = @coordination_envelope ||= CoordinationEnvelope.new(reports)

    # LA CONTRIBUTION AU POT COMMUN des activités sous règle (2026-10-07) : ce
    # que les bilans clôturés ont versé, ce que les bilans ouverts promettent.
    def contribution_summary
      @contribution_summary ||= begin
        closed, open = reports.map(&:contribution).select(&:applicable?).partition(&:closed?)
        { closed_cents: closed.sum(&:common_pot_cents), closed_count: closed.size,
          open_cents: open.sum(&:common_pot_cents), open_count: open.size }
      end
    end

    # Agrégat par type d'activité (les activités sans type sont regroupées sous nil).
    def by_type
      rows.group_by { |r| r[:activity].training_type }.map do |type, rs|
        {
          type: type, count: rs.size,
          registrations_cents: rs.sum { |r| r[:registrations_cents] },
          other_revenue_cents: rs.sum { |r| r[:other_revenue_cents] },
          revenue_excl_vat_cents: rs.sum { |r| r[:registrations_excl_vat_cents] + r[:other_revenue_excl_vat_cents] },
          expenses_cents: rs.sum { |r| r[:expenses_cents] },
          net_cents: rs.sum { |r| r[:net_cents] }
        }
      end.sort_by { |g| g[:type]&.name.to_s }
    end

    def totals
      {
        registrations_cents: rows.sum { |r| r[:registrations_cents] },
        other_revenue_cents: rows.sum { |r| r[:other_revenue_cents] },
        registrations_excl_vat_cents: rows.sum { |r| r[:registrations_excl_vat_cents] },
        revenue_excl_vat_cents: rows.sum { |r| r[:registrations_excl_vat_cents] + r[:other_revenue_excl_vat_cents] },
        expenses_cents: rows.sum { |r| r[:expenses_cents] },
        net_cents: rows.sum { |r| r[:net_cents] },
        expected_cents: reports.sum(&:expected_cents),
        discounts_cents: reports.sum(&:discounts_cents),
        outstanding_cents: outstanding_cents
      }
    end

    # RESTE À ENCAISSER = attendu (engagé par les inscriptions) − encaissé (paiements `paid`).
    # QUI N'A PAS PAYÉ : c'est l'information la plus actionnable d'Academio, et elle
    # n'existait sur AUCUN écran (le Reporting ne montrait que l'attendu, le Bilan que
    # l'encaissé — jamais l'écart). Jamais négatif : un trop-perçu n'est pas un reste à
    # encaisser, c'est un autre problème, qui ne se règle pas ici.
    def outstanding_cents
      [ reports.sum(&:expected_cents) - rows.sum { |r| r[:registrations_cents] }, 0 ].max
    end

    # Reste à encaisser par activité — celles qui doivent encore de l'argent, en tête.
    # Refonte, étape 6 (2026-10-16) — chaque ligne sépare l'EN RETARD de l'ATTENDU
    # (Academio::LatePayments). Le retard ne dépasse jamais le reste à encaisser :
    # c'est une part de ce reste, pas un second chiffre.
    def outstanding_rows
      @outstanding_rows ||= reports.select { |r| r.outstanding_cents.positive? }
             .map do |r|
               late = late_by_activity[r.activity.id]
               late_cents = [ late&.cents.to_i, r.outstanding_cents ].min
               { activity: r.activity, expected_cents: r.expected_cents,
                 paid_cents: r.registrations_cents, outstanding_cents: r.outstanding_cents,
                 late_cents: late_cents, late_count: late&.count.to_i,
                 upcoming_cents: r.outstanding_cents - late_cents }
             end
             .sort_by { |row| [ -row[:late_cents], -row[:outstanding_cents] ] }
    end

    def late_by_activity
      @late_by_activity ||= LatePayments.by_activity(activities)
    end

    # Les trois chiffres de tête, à la Stripe : encaissé, attendu, en retard.
    def money_status
      rows = outstanding_rows
      { paid_cents: totals[:registrations_cents],
        upcoming_cents: rows.sum { |row| row[:upcoming_cents] },
        late_cents: rows.sum { |row| row[:late_cents] },
        late_count: rows.sum { |row| row[:late_count] } }
    end

    # DE L'ARGENT A-T-IL CIRCULÉ ? (encaissé, autres recettes, dépenses) — c'est ce qui décide
    # d'afficher les TABLEAUX. Ne PAS y mêler le reste à encaisser : celui-ci porte sa propre
    # section, et le confondre avec `any?` ramènerait les soixante cellules à « 0,00 € » qui
    # simulent de la donnée — le défaut même qu'on a corrigé.
    def any?
      rows.any? { |r| r[:registrations_cents].positive? || r[:other_revenue_cents].positive? || r[:expenses_cents].positive? }
    end

    # Y a-t-il QUELQUE CHOSE à montrer sur cet écran ? (de l'argent qui a circulé, OU de
    # l'argent qui reste dû). Gouverne l'état vide, pas les tableaux.
    def anything?
      any? || outstanding_cents.positive?
    end
  end
end
