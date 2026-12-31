# Epic #355 — Phase 6. Demande « devenir membre effectif » d'une adhésion : déposée
# depuis le profil My Semisto, décidée à l'AG (l'AG accepte les nouveaux effectifs —
# décision epic n°6). Patron référentiel hub-scopé (PAS un recordable, hors API).
class FullMemberRequest < ApplicationRecord
  self.table_name = "effectif_requests" # the column and table names stay as they were
  STATUSES = %w[pending accepted declined].freeze
  MOTIVATION_MAX = 2000

  belongs_to :hub
  belongs_to :member_enrollment
  scope_regime :hub # ISC-204

  validates :status, inclusion: { in: STATUSES }
  validates :motivation, length: { maximum: MOTIVATION_MAX }
  # Jamais deux demandes en attente pour la même adhésion (règle epic).
  validates :member_enrollment_id, uniqueness: { conditions: -> { where(status: "pending") }, if: :pending? }

  scope :pending, -> { where(status: "pending") }

  # Une demande refusée avant d'être enregistrée : `code` dit pourquoi
  # (`already_effectif`, `request_pending`, `invalid`), `message` le dit à la
  # personne, `field` nomme le champ fautif quand il y en a un.
  class Refused < StandardError
    attr_reader :code, :field

    def initialize(code, message, field: nil)
      @code = code
      @field = field
      super(message)
    end
  end

  # La demande « devenir membre effectif » d'une adhésion, comme l'écran My
  # Semisto et l'API v2 la déposent : jamais pour un effectif, jamais deux en
  # attente ; un e-mail de confirmation au demandeur, une alerte à chaque admin
  # du hub. Rend la demande et l'avis à afficher (daté de la prochaine AG).
  def self.submit!(enrollment, motivation: nil)
    raise Refused.new("already_effectif", I18n.t("my_semisto.membership.already_effectif")) if enrollment.membership_type == "effectif"
    if enrollment.full_member_requests.pending.exists?
      raise Refused.new("request_pending", I18n.t("my_semisto.membership.request_already_pending"))
    end

    motivation = motivation.to_s.strip.presence
    if motivation && motivation.length > MOTIVATION_MAX
      raise Refused.new("invalid", I18n.t("my_semisto.membership.motivation_too_long", max: MOTIVATION_MAX), field: "motivation")
    end

    request = enrollment.full_member_requests.create!(hub: enrollment.hub, motivation: motivation)
    MembershipMailer.full_member_request_confirmation(request).deliver_later
    enrollment.hub.memberships.where(role: "admin").includes(:user).find_each do |membership|
      MembershipMailer.full_member_request_admin_alert(request, membership.user).deliver_later
    end

    next_assembly = GeneralAssembly.next_for(enrollment.hub)
    notice = if next_assembly
      I18n.t("my_semisto.membership.request_sent_with_ag", date: I18n.l(next_assembly.held_on, format: :long))
    else
      I18n.t("my_semisto.membership.request_sent_no_ag")
    end
    [ request, notice ]
  end

  def pending? = status == "pending"

  # Acceptation — chemin canonique : passe l'adhésion en effectif à la date de l'AG
  # (journalisé via change_type!, P1) et clôt la demande.
  def accept!(effective_on: Date.current)
    transaction do
      member_enrollment.change_type!("effectif", effective_on: effective_on)
      update!(status: "accepted", decided_on: effective_on)
    end
  end

  def decline!(on: Date.current)
    update!(status: "declined", decided_on: on)
  end
end
