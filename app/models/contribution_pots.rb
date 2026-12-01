# LES POTS (2026-10-07) — le pot commun de Semisto et le pot de chaque pôle,
# lus comme la SOMME des clôtures de bilan. Aucun solde n'est stocké : il ne
# peut donc pas dériver de ce qui l'a produit, et rouvrir un bilan le fait
# sortir des pots sans écriture compensatoire.
#
# Ce sont des enveloppes suivies dans Terranova, pas des comptes bancaires
# (décision du 2026-10-07) : l'argent reste sur le compte de l'ASBL.
#
# `range` borne par date de CLÔTURE (la période de Finances) ; sans range,
# depuis le début.
class ContributionPots
  PolePot = Struct.new(:pole, :cents, :count, keyword_init: true)
  # Semisto Experience (étape 7) — chaque projet a son pot : ce que les
  # clôtures lui ont versé (part « projet » d'une répartition Experience).
  ProjectPot = Struct.new(:project, :cents, :count, keyword_init: true)

  attr_reader :hub, :range

  def initialize(hub, range: nil)
    @hub = hub
    @range = range
  end

  def closings
    scope = ContributionClosing.where(hub_id: hub.id)
    scope = scope.where(closed_at: range.first.beginning_of_day..range.last.end_of_day) if range
    scope
  end

  def common_cents = @common_cents ||= closings.sum(:common_pot_cents)
  def count = @count ||= closings.count
  def any? = count.positive?

  # Un pot par pôle qui a au moins une clôture, dans l'ordre des pôles.
  def pole_pots
    @pole_pots ||= begin
      sums = closings.group(:pole_id).sum(:pole_pot_cents)
      counts = closings.group(:pole_id).count
      hub.poles.order(:position).select { |p| counts.key?(p.id) }
         .map { |p| PolePot.new(pole: p, cents: sums[p.id].to_i, count: counts[p.id]) }
    end
  end

  # Un pot par projet qui a reçu au moins une part, par montant décroissant.
  def project_pots
    @project_pots ||= begin
      scope = closings.where.not(pot_project_id: nil)
      sums = scope.group(:pot_project_id).sum(:project_pot_cents)
      counts = scope.group(:pot_project_id).count
      Project.where(id: sums.keys, hub_id: hub.id).map { |p| ProjectPot.new(project: p, cents: sums[p.id].to_i, count: counts[p.id]) }
             .sort_by { |pp| -pp.cents }
    end
  end

  # Le pot d'UN projet, depuis le début.
  def self.project_cents(project) = ContributionClosing.where(pot_project_id: project.id).sum(:project_pot_cents)

  def to_h
    {
      common_pot_cents: common_cents, closings_count: count,
      pole_pots: pole_pots.map { |pp| { pole_id: pp.pole.id, pole: pp.pole.label, cents: pp.cents, closings_count: pp.count } },
      project_pots: project_pots.map { |pp| { project_id: pp.project.id, project: pp.project.name, cents: pp.cents, closings_count: pp.count } }
    }
  end
end
