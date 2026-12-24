# 2026-11-04 — « QUI A SEMÉ » (Food Forest Heroes, étape 2) : les heures
# données (pointées en « Semos », `billable = false`) pour une mission, et les
# Semos qu'elles ont réellement crédités (écritures `volunteer_grant` non
# contre-passées).
#
# LES HEURES D'UNE MISSION (Michael, 2026-12-24). Une mission peut être reliée à
# un projet au long cours : une journée de plantation dans un chantier de
# plusieurs années. Toutes les heures du projet ne sont donc pas les siennes.
# Seules comptent les heures :
#   - de ses HEROES : engagement accepté, ou mission accomplie (« Mission
#     accomplie » remercie aussi qui a été appelé sans cliquer son engagement) ;
#   - pendant la mission : ses dates si elle est ponctuelle ; sinon (un rôle, ou
#     une date qui manque) du jour de l'engagement (ou de l'appel) à celui du départ.
# La règle vit dans `sheets_of`, lue par la mission, le contrôle nocturne
# (l'enveloppe), le Hero du mois et le défi de la semaine.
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

  HOURS_OF_MISSION = <<~SQL.squish.freeze
    EXISTS (
      SELECT 1 FROM recordings
      JOIN missions ON missions.project_id = recordings.bucket_id
      JOIN mission_assignments ON mission_assignments.mission_id = missions.id
      JOIN users ON users.member_id = mission_assignments.member_id
      WHERE recordings.recordable_type = 'Timesheet' AND recordings.recordable_id = timesheets.id
        AND users.id = timesheets.user_id
        AND missions.id IN (:missions)
        AND (mission_assignments.engagement_accepted_at IS NOT NULL OR mission_assignments.end_kind = 'completed')
        AND timesheets.worked_on >= COALESCE(
          CASE WHEN missions.duration_kind = 'one_off' THEN missions.starts_on END,
          mission_assignments.started_on,
          (mission_assignments.created_at AT TIME ZONE 'UTC' AT TIME ZONE :zone)::date)
        AND timesheets.worked_on <= COALESCE(
          CASE WHEN missions.duration_kind = 'one_off' THEN missions.ends_on END,
          (mission_assignments.ended_at AT TIME ZONE 'UTC' AT TIME ZONE :zone)::date, 'infinity')
    )
  SQL

  # Les lignes d'heures données pour une ou plusieurs missions, chacune une fois.
  def self.sheets_of(missions)
    Timesheet.where(id: Recording.active.where(recordable_type: "Timesheet").select(:recordable_id), billable: false)
             .where(HOURS_OF_MISSION, missions: Mission.where(id: missions).select(:id), zone: Time.zone.tzinfo.name)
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
    @sheets ||= mission.project_id ? self.class.sheets_of(mission).order(:worked_on, :id).to_a : []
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
