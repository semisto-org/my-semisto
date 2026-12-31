# v2 : l'onglet Reporting › Finances de l'Academy (`GET /api/v1/my/academy/reporting/finances`),
# sérialisé depuis `Academio::FinancialReport`, le service que lit l'écran v1
# `/academio/finances` (ex-« Argent »). Aucun montant n'est recalculé ici : chaque
# chiffre est celui de la v1, en centimes d'euro.
#
# Les liens mènent à l'outil « Formation » de chaque session (v1) tant que sa
# version React n'existe pas.
class AcademyFinancesResource
  include Alba::Resource


  root_key :academy_finances

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:sous_onglets) { |_| AcademyActivitiesResource.sous_onglets(:reporting) }

  # Les trois chiffres de tête, à la Stripe : encaissé, attendu, en retard.
  attribute :statut do |r|
    s = r.money_status
    { collected_cents: s[:paid_cents], expected_cents: s[:upcoming_cents],
      overdue_cents: s[:late_cents], overdue_people: s[:late_count] }
  end

  # Recettes, dépenses et solde : hors TVA. Attendu, remises, reste à encaisser :
  # TVA comprise, ce que les participant·es paient.
  attribute :totaux do |r|
    t = r.totals
    { revenues_cents: t[:revenue_excl_vat_cents],
      registrations_cents: t[:registrations_excl_vat_cents],
      expenses_cents: t[:expenses_cents],
      balance_cents: t[:net_cents],
      expected_cents: t[:expected_cents],
      discounts_cents: t[:discounts_cents],
      remainder_to_collect_cents: t[:outstanding_cents] }
  end

  # La contribution au pot commun des activités sous règle : versée (bilans
  # clôturés), estimée (bilans ouverts). La v1 n'en dit rien quand aucune
  # activité n'est sous règle.
  attribute :shared_pot do |r|
    c = r.contribution_summary
    { paid_cents: c[:closed_cents], closed_balances: c[:closed_count],
      estime_cents: c[:open_cents], open_balances: c[:open_count] }
  end

  # What each season (September to August) leaves to pay a coordinator: finished
  # activities only, excl. VAT, after the common pot. `upcoming` is cashed but not
  # earned yet. `year` is null for activities without a date.
  attribute :seasons do |r|
    default = r.coordination_envelope.default_season
    r.coordination_envelope.seasons.map do |s|
      { year: s.year, label: s.label, over: s.over, default: s.equal?(default),
        finished: AcademyFinancesResource.envelope(s.finished),
        upcoming: AcademyFinancesResource.envelope(s.upcoming),
        by_type: AcademyFinancesResource.envelope_by_type(s.finished) }
    end
  end

  # Reste à encaisser par activité, celles en retard en tête (ordre de la v1).
  attribute :remainder_to_collect do |r|
    r.outstanding_rows.map do |row|
      AcademyFinancesResource.activite(row[:activity]).merge(
        expected_cents: row[:expected_cents], collected_cents: row[:paid_cents],
        remainder_cents: row[:outstanding_cents], overdue_cents: row[:late_cents],
        overdue_people: row[:late_count]
      )
    end
  end

  # De l'argent a-t-il circulé ? (gouverne les deux tableaux, comme en v1) et y
  # a-t-il quoi que ce soit à montrer ? (gouverne l'état vide).
  attribute(:money_moved) { |r| r.any? }
  attribute(:vide) { |r| !r.anything? }

  attribute :by_type do |r|
    next [] unless r.any?

    r.by_type.map do |g|
      type = g[:type]
      { type: type && { id: type.id, nom: type.name, couleur: type.color.presence },
        activites: g[:count],
        revenues_cents: g[:revenue_excl_vat_cents],
        expenses_cents: g[:expenses_cents],
        balance_cents: g[:net_cents] }
    end
  end

  attribute :by_activity do |r|
    next [] unless r.any?

    r.rows.map do |row|
      c = row[:contribution]
      e = r.coordination_envelope.row_for(row[:activity])
      AcademyFinancesResource.activite(row[:activity]).merge(
        type: row[:activity].training_type&.name,
        registrations_cents: row[:registrations_excl_vat_cents],
        pending_cents: row[:pending_cents],
        other_revenues_cents: row[:other_revenue_excl_vat_cents],
        expenses_cents: row[:expenses_cents],
        balance_cents: row[:net_cents],
        shared_pot: (c&.applicable? ? { cents: c.common_pot_cents, cloture: c.closed? } : nil),
        season: e.season, finished: e.finished,
        shared_cents: e.shared_cents, available_cents: e.available_cents
      )
    end
  end

  attribute(:liens) { |_| { administratif_depenses: Academio::ReactLinks.depenses } }

  def self.envelope(rows)
    { activities: rows.size, revenue_cents: rows.sum(&:revenue_cents), expenses_cents: rows.sum(&:expenses_cents),
      shared_cents: rows.sum(&:shared_cents), available_cents: rows.sum(&:available_cents) }
  end

  def self.envelope_by_type(rows)
    rows.group_by { |row| row.report.activity.training_type }.sort_by { |type, _| [ type ? 0 : 1, type&.name.to_s ] }.map do |type, rs|
      { type: type && { id: type.id, nom: type.name, couleur: type.color.presence } }.merge(envelope(rs))
    end
  end

  def self.activite(project)
    { id: project.id, nom: project.name, url: AcademyActivitiesResource.session_link(project) }
  end
end
