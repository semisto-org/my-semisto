# Epic #355 — Phase 1. Une cotisation datée d'un membre : période couverte, montant,
# origine et statut de paiement. `source` distingue une cotisation payée (en ligne /
# manuellement) d'une adhésion offerte (promotion admin P2, ou opt-in Academy P4).
# `participant` renseigné quand l'adhésion découle d'une inscription Academy. Patron
# référentiel hub-scopé (montants en cents, PAS un recordable, exclu de l'API).
class MembershipFee < ApplicationRecord
  # `offered_design_client` (2026-08-13) — l'année offerte au client du Design
  # Labs à sa première facture (règle Michael). Source PROPRE et non
  # `offered_manual` : quand viendra le renouvellement (#413), on doit pouvoir
  # dire « ces adhésions-là venaient d'un chantier de design » sans deviner.
  SOURCES  = %w[paid_online paid_manual offered_activity offered_manual offered_design_client].freeze
  STATUSES = %w[pending paid].freeze
  # Une cotisation RÉGLÉE (par le membre) vs une adhésion OFFERTE (promotion admin,
  # opt-in Academy). Les deux comptent dans `paid_through` — l'adhésion est en ordre
  # dans les deux cas — mais elles n'ont pas la même valeur d'engagement : une
  # adhésion offerte n'est pas un abonnement, la renouveler en cotisation payante
  # est une décision de campagne et non un automatisme (#413).
  PAID_SOURCES    = %w[paid_online paid_manual].freeze
  OFFERED_SOURCES = %w[offered_activity offered_manual offered_design_client].freeze

  belongs_to :hub
  belongs_to :member_enrollment
  belongs_to :participant, optional: true
  has_many :payments, as: :payable, dependent: :nullify # P3 — paiement en ligne (/pay/:token)
  scope_regime :hub # ISC-204
  include BelongsToStructure # #405 — une cotisation est due À UNE structure
  # …et cette structure est celle de l'ADHÉSION, pas le défaut du hub : c'est
  # l'adhésion qui dit à quelle ASBL le membre cotise. `prepend` est REQUIS : le
  # défaut automatique du concern est enregistré à l'`include` ci-dessus, donc
  # avant cette ligne — sans prepend il poserait le défaut du hub le premier et
  # l'héritage depuis l'adhésion ne s'appliquerait jamais.
  before_validation -> { self.structure ||= member_enrollment&.structure }, prepend: true

  validates :starts_on, :ends_on, presence: true
  validates :amount_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :source, inclusion: { in: SOURCES }
  validates :status, inclusion: { in: STATUSES }
  validate :ends_on_after_starts_on

  scope :paid,    -> { where(status: "paid") }
  scope :pending, -> { where(status: "pending") }

  def paid? = status == "paid"
  def offered? = OFFERED_SOURCES.include?(source)

  def amount_euros = amount_cents.to_i / 100.0

  # Le Payment `pending` qui adresse cette cotisation (page /pay/:token). Créé par
  # le job de renouvellement, la campagne, ou à la demande.
  def pending_payment
    payments.find_by(status: "pending")
  end

  # P3 — passage à `paid`, chemin UNIQUE quel que soit le canal (webhook Stripe OU
  # marquage manuel d'un virement reçu). Invariant modèle : chaque cotisation qui
  # devient payée déclenche l'email « votre cotisation est en ordre jusqu'au X »
  # (règle epic : jamais de paiement silencieux). Idempotent.
  def mark_paid!(on: Time.current, source: nil)
    return false if paid?
    update!(status: "paid", paid_at: on, source: source.presence || self.source)
    MembershipMailer.payment_confirmation(self).deliver_later
    true
  end

  # Rappel À LA DEMANDE (Administratio › Membres, retour Michael 2026-10-20) : un
  # admin relance UN membre précis dont la cotisation reste à régler — jamais en
  # masse. L'email porte le même lien de paiement que la demande ; s'il manque
  # (cotisation ouverte sans Payment), on le crée. Partagé écran ↔ API.
  # Renvoie false quand il n'y a rien à rappeler (payée, 0 €, membre sans email).
  def send_reminder!
    return false if paid? || amount_cents.to_i.zero? || member_enrollment.member.email.blank?

    payment = pending_payment || payments.create!(amount_cents: amount_cents, kind: "full", status: "pending")
    return false unless payment.payable?

    MembershipMailer.reminder(self).deliver_later
    update_column(:reminded_at, Time.current)
    true
  end

  # Appelé par Payment#mark_paid! (webhook Stripe) — paiement en ligne confirmé.
  def handle_payment_paid!(payment)
    mark_paid!(on: payment.paid_at || Time.current, source: "paid_online")
  end

  private

  def ends_on_after_starts_on
    return if starts_on.blank? || ends_on.blank?
    errors.add(:ends_on, :invalid) if ends_on < starts_on
  end
end
