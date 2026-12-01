# UN SIGNALEMENT DU CONTRÔLE NOCTURNE (epic #826, D7, P14, P55, ISC-1610).
#
# Le contrôle (`Semos::Control`) passe chaque nuit, avant l'émission. Il signale
# une ligne d'heures « Semos » qu'une règle fixe tient pour invraisemblable, ou
# une rupture de la chaîne du registre :
#
#   day_total    — plus de 12 h pointées par la personne ce jour-là ;
#   week_total   — plus de 60 h pointées dans la semaine ;
#   duplicate    — la même ligne (projet, jour, heures, description) deux fois ;
#   chain_broken — la chaîne du registre ne se vérifie plus (pas de personne) ;
#   mission_envelope — 2026-11-04, Food Forest Heroes : une heure au-delà de
#                  l'enveloppe d'heures de sa mission (le mois pour un rôle, le
#                  total pour une mission ponctuelle). Le référent de la
#                  mission ou un admin du hub dit « ok » depuis la mission.
#
# Une ligne signalée N'EST PAS créditée tant que le signalement attend (D7 :
# gelée pour revue humaine, jamais de reprise). Le groupe de pilotage :
#   cleared  — valide : la ligne est créditée la nuit suivante ;
#   rejected — écarte, avec un mot envoyé à la personne : la ligne ne sera
#              jamais créditée telle quelle ;
#   lifted   — la nuit a levé le signalement d'elle-même : la personne a
#              corrigé son pointage et la règle ne s'applique plus.
# Une ligne validée qui grossit ensuite (8 h devenues 20 h) est signalée à
# nouveau : la validation portait sur `hours`.
class SemosFlag < ApplicationRecord
  KINDS = %w[day_total week_total duplicate chain_broken mission_envelope].freeze
  STATUSES = %w[pending cleared rejected lifted].freeze
  HOLDING = %w[pending rejected].freeze

  belongs_to :hub
  scope_regime :hub
  belongs_to :timesheet, optional: true
  belongs_to :user, optional: true
  belongs_to :reviewed_by, class_name: "User", optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :review_note, presence: true, if: -> { status == "rejected" }

  scope :pending, -> { where(status: "pending") }
  scope :holding, -> { where(status: HOLDING) }
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  def pending? = status == "pending"
  def chain? = kind == "chain_broken"

  # Ce que le signalement dit, en clair — la règle et ce qui la dépasse.
  # `data` porte les valeurs déjà mises en forme par le contrôle.
  def reason = I18n.t("semos.flags.reasons.#{kind}", **data.symbolize_keys)

  # « Jardin de l'école · 14 octobre 2026 · 14 h » : la ligne retenue, telle
  # que la personne l'a pointée. Recopiée au signalement (`hours`, `worked_on`)
  # pour survivre à la purge de la ligne.
  def line_label
    return nil if chain?
    hours_text = ActiveSupport::NumberHelper.number_to_rounded(hours.to_d, precision: 2, strip_insignificant_zeros: true, separator: ",")
    [ timesheet&.recording&.bucket&.name, worked_on && Semos.date(worked_on), "#{hours_text} h" ].compact_blank.join(" · ")
  end

  def clear!(by:)
    update!(status: "cleared", reviewed_by: by, reviewed_at: Time.current, review_note: nil)
  end

  def reject!(by:, note:)
    update!(status: "rejected", reviewed_by: by, reviewed_at: Time.current, review_note: note.to_s.squish.presence)
  end

  # La décision part à la personne, par email (validée, ou écartée avec le mot).
  def notify_reviewed_later
    member = user&.member
    return if member.nil? || member.email.blank?
    MySemistoMailer.semos_flag_reviewed(flag_id: id, member: member).deliver_later
  end
end
