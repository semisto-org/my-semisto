# v2 : les SUBSIDES d'Administratif en React (`/app/administration/subsidies`),
# tels que l'écran v1 `Administratio::SubsidiesController` les compose : les
# subsides d'UNE structure (accordé, reçu, à recevoir, justifié, à justifier,
# l'échéance du rapport), et la fiche d'un subside pour le tiroir avec ses
# tranches (recettes reliées), ses dépenses justifiées et les pièces qu'on
# peut encore y relier. Tout le calcul vit dans `Subsidy`. Lecture pure.
class Administratio::SubsidesVue
  TABLE = "subsidies".freeze
  MONTANTS = %w[granted received to_receive justified to_justify].freeze

  attr_reader :hub, :user, :structure

  def initialize(hub:, user:, structure:)
    @hub, @user, @structure = hub, user, structure
  end

  def subsides
    @subsides ||= hub.subsidies.where(structure: structure).includes(:funder, :revenues, :expenses, :project, :pole).ordered.to_a
  end

  def as_json(*)
    accordes = subsides.select(&:granted?)
    {
      sous_titre: I18n.t("administratio.subsidies.subtitle", structure: structure.name),
      en_cours: {
        granted_cents: accordes.sum(&:granted_cents), received_cents: accordes.sum(&:received_cents), to_receive_cents: accordes.sum(&:to_receive_cents)
      },
      colonnes: Administratio::DepensesVue.colonnes_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      lignes: subsides.map { |s| self.class.ligne(s) },
      totaux: MONTANTS.to_h { |m| [ "#{m}_cents", subsides.sum(&:"#{m}_cents") ] }.merge("nombre" => subsides.size),
      options: options,
      vide: subsides.empty? ? t("empty") : nil,
      aide: t("kpi_hint")
    }
  end

  # Une rangée du tableau (aussi rendue seule après l'édition d'une cellule).
  def self.ligne(s)
    {
      id: s.id, title: s.title, funder: s.funder_label, reference: s.reference.presence,
      project: s.project && { id: s.project.id, name: s.project.name }, pole: s.pole&.label,
      status: { cle: s.status, libelle: statut(s.status) },
      granted_cents: s.granted_cents, received_cents: s.received_cents, to_receive_cents: s.to_receive_cents,
      justified_cents: s.justified_cents, to_justify_cents: s.to_justify_cents,
      decided_on: s.decided_on&.iso8601, report_due_on: s.report_due_on&.iso8601, report: rapport(s)
    }
  end

  # La fiche du tiroir : les chiffres, les faits, les pièces reliées et
  # celles qu'on peut y relier (`Subsidy#candidate_revenues`, `#candidate_expenses`).
  def self.fiche(s)
    tranches = s.revenues.order(Arel.sql("COALESCE(date, created_at::date)")).to_a
    depenses = s.expenses.order(Arel.sql("COALESCE(invoice_date, created_at::date)")).to_a
    ligne(s).merge(
      structure: { id: s.structure.id, nom: s.structure.name },
      funder_id: s.funder_id, funder_name: s.funder_name.presence, project_id: s.project_id, pole_id: s.pole_id,
      announced_cents: s.announced_cents,
      period_starts_on: s.period_starts_on&.iso8601, period_ends_on: s.period_ends_on&.iso8601, reported_on: s.reported_on&.iso8601,
      notes: s.notes.presence,
      installments: tranches.map { |r| tranche(r) },
      expenses: depenses.map { |e| depense(e) },
      candidats: { installments: s.candidate_revenues.map { |r| tranche(r) }, expenses: s.candidate_expenses.map { |e| depense(e) } }
    )
  end

  def self.tranche(r)
    { id: r.id, nom: r.name.presence || r.piece_reference, reference: r.piece_reference, date: (r.date || r.created_at.to_date).iso8601,
      montant_cents: r.total_incl_vat_cents.to_i, recue: r.received?, rubrique_subsides: r.legal_rubric == "subsides", categorie: r.category.presence }
  end

  def self.depense(e)
    { id: e.id, nom: e.name.presence || e.piece_reference, reference: e.piece_reference, date: (e.invoice_date || e.created_at.to_date).iso8601,
      montant_cents: e.amount_excl_vat_cents.to_i, categorie: e.category.presence }
  end

  # L'échéance du rapport de justification (v1 `_report`) : done, late, soon, later, ou nil.
  def self.rapport(s)
    etat = s.report_state or return nil
    { etat: etat.to_s, libelle: I18n.t("administratio.subsidies.report.#{etat}",
                                      due: (I18n.l(s.report_due_on) if s.report_due_on), done: (I18n.l(s.reported_on) if s.reported_on)) }
  end

  def self.statut(cle) = I18n.t("administratio.subsidies.statuses.#{cle}")

  private

  # Les listes du formulaire et des cellules : structures, états, pôles. Le
  # pouvoir subsidiant et le projet se cherchent (`/my/administration/contacts`, `/projects`).
  def options
    {
      structures: hub.structures.ordered.map { |s| { id: s.id, nom: s.name } },
      statuts: Subsidy::STATUSES.map { |c| { cle: c, libelle: self.class.statut(c) } },
      poles: hub.poles.order(:position, :label).map { |p| { cle: p.id.to_s, libelle: p.label } }
    }
  end

  def t(cle, **args) = I18n.t("administratio.subsidies.#{cle}", **args)
end
