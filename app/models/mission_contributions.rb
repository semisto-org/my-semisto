# 2026-11-04 — « QUI A SEMÉ » (Food Forest Heroes, étape 2) : les heures
# données (pointées en « Semos », `billable = false`) sur le projet d'une
# mission, et les Semos qu'elles ont réellement crédités (écritures
# `volunteer_grant` non contre-passées).
#
# Ce que chacun voit (décision du 2026-11-03) : les membres lisent les prénoms
# et le total collectif ; les heures, Semos et dates de chaque personne ne
# sont lus que par elle-même et par les admins du hub. Un membre qui a coché
# « ne pas afficher mon nom » (`hide_from_heroes`) compte dans le total sans
# apparaître dans la liste.
class MissionContributions
  Row = Data.define(:member, :user_id, :hours, :semos_cents, :first_on, :last_on) do
    def first_name = member&.first_name.presence || member&.display_name
  end

  attr_reader :mission

  def initialize(mission)
    @mission = mission
  end

  def any? = sheets.any?
  def total_hours = sheets.sum(&:hours)
  def total_semos_cents = semos_by_sheet.values.sum

  # Les heures de la période d'enveloppe en cours (le mois pour un rôle, tout
  # pour une mission ponctuelle).
  def hours_in_period(date = Date.current)
    period = mission.envelope_period_for(date)
    sheets.select { |s| period.nil? || period.cover?(s.worked_on) }.sum(&:hours)
  end

  def rows
    @rows ||= sheets.group_by(&:user_id).map do |user_id, list|
      Row.new(member: members[user_id], user_id: user_id, hours: list.sum(&:hours),
              semos_cents: list.sum { semos_by_sheet[_1.id].to_i },
              first_on: list.map(&:worked_on).min, last_on: list.map(&:worked_on).max)
    end.sort_by { |row| [ -row.hours, row.first_name.to_s ] }
  end

  # La liste nominative publique : sans ceux qui ont demandé à ne pas y être.
  def public_rows = rows.reject { |row| row.member.nil? || row.member.hide_from_heroes? }

  def row_for(member) = member && rows.detect { |row| row.member&.id == member.id }

  def sheets
    @sheets ||= if mission.project_id
      Timesheet.where(id: Recording.active.where(recordable_type: "Timesheet", bucket_id: mission.project_id).select(:recordable_id),
                      billable: false).order(:worked_on, :id).to_a
    else
      []
    end
  end

  private

  def members
    @members ||= User.where(id: sheets.map(&:user_id).uniq).includes(:member).to_h { [ _1.id, _1.member ] }
  end

  def semos_by_sheet
    @semos_by_sheet ||= SemosEntry.where(kind: "volunteer_grant", source_type: "Timesheet", source_id: sheets.map(&:id))
                                  .where.missing(:reversal).group(:source_id).sum(:amount_cents)
  end
end
