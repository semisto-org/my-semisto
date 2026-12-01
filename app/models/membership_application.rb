# Adhésion en autonomie (2026-10-14) — la DEMANDE D'ADHÉSION déposée sur la page
# publique `/join/:hub` par une personne que Terranova ne connaît pas encore.
#
# Elle porte ce qu'on sait AVANT le paiement : nom, e-mail, niveau et montant. C'est
# elle que le Payment règle (`payable`). L'adhésion, la cotisation payée et l'e-mail
# de bienvenue ne naissent qu'au paiement confirmé (`handle_payment_paid!`), parce que
# l'adhésion EST le gate de My Semisto : la créer au dépôt du formulaire ouvrirait le
# portail à qui n'a rien payé.
#
# Au paiement, le Payment est RE-POINTÉ sur la cotisation qu'il vient de régler : à
# partir de là c'est une cotisation comme les autres (page /payer avec l'échéance,
# compta « Cotisations », rapprochement), sans un seul cas particulier en aval.
#
# Les niveaux (Graine, Arbre, Forêt) sont des MULTIPLES du barème adhérent du hub
# (Administratio › Barèmes) : changer le barème change les trois montants. Graine =
# la cotisation de base ; Arbre et Forêt = cotisation de soutien. Ce sont aussi les
# noms des futurs packs de soutien du site, dont la part « don » passe par la
# Fondation Roi Baudouin et JAMAIS par ici : ce qui est payé ici va à l'ASBL.
class MembershipApplication < ApplicationRecord
  LEVELS = { "graine" => 1, "arbre" => 2, "foret" => 4 }.freeze
  STATUSES = %w[pending completed].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  include BelongsToStructure # l'ASBL à laquelle on adhère
  belongs_to :member_enrollment, optional: true
  belongs_to :membership_fee, optional: true
  has_many :payments, as: :payable, dependent: :nullify

  # Champs du formulaire public, non stockés : la case de consentement (qui pose
  # `consented_at`) et le mode de paiement (transmis à Stripe Checkout).
  attr_accessor :consent, :payment_method

  normalizes :email, with: ->(e) { e.to_s.strip.downcase }
  normalizes :name, with: ->(n) { n.to_s.squish }

  validates :name, presence: true, length: { maximum: 200 }
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 254 }
  validates :level, inclusion: { in: LEVELS.keys }
  validates :amount_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :status, inclusion: { in: STATUSES }
  validates :consented_at, presence: true

  scope :pending, -> { where(status: "pending") }

  def completed? = status == "completed"

  # Le barème adhérent en vigueur aujourd'hui pour ce hub (structure par défaut) ;
  # nil = le hub n'a pas ouvert l'adhésion en ligne (pas de barème → pas de page).
  def self.base_rate_for(hub)
    MembershipFeeRate.rate_for(hub: hub, membership_type: "adherent")
  end

  # Montant (cents) de chaque niveau pour ce barème, dans l'ordre d'affichage.
  def self.amounts_for(rate)
    LEVELS.transform_values { |factor| rate.amount_cents.to_i * factor }
  end

  # Dépôt du formulaire : la demande + son Payment en attente, dans la même
  # transaction. Le montant vient TOUJOURS du barème, jamais du formulaire.
  # Lève RecordInvalid si la demande est incomplète.
  def self.submit!(hub:, name:, email:, level:, consent:)
    rate = base_rate_for(hub) or raise ActiveRecord::RecordNotFound
    level = LEVELS.key?(level.to_s) ? level.to_s : "graine"
    transaction do
      application = create!(
        hub: hub, structure: rate.structure, name: name, email: email, level: level,
        amount_cents: amounts_for(rate)[level],
        consented_at: (Time.current if ActiveModel::Type::Boolean.new.cast(consent))
      )
      Payment.create!(payable: application, amount_cents: application.amount_cents, kind: "full", status: "pending")
      application
    end
  end

  def pending_payment = payments.find_by(status: "pending")

  # Libellé sur Stripe Checkout et la page /payer tant que la demande n'est pas réglée.
  def payment_description
    I18n.t("public.membership.payment_description", year: Date.current.year, hub: hub.name)
  end

  # Appelé par Payment (callback `notify_payable_paid`) au paiement confirmé, quel
  # que soit le chemin (webhook Stripe, rapprochement d'un virement). Idempotent.
  #
  #   • personne inconnue → Member + adhésion adhérent + cotisation payée d'un an
  #     + e-mail de bienvenue ;
  #   • déjà membre du hub → la cotisation prolonge sa couverture (elle commence au
  #     lendemain de `paid_through` si celle-ci court encore) + e-mail de
  #     confirmation de paiement. Jamais de seconde adhésion.
  def handle_payment_paid!(payment)
    return if completed?

    paid_on = (payment.paid_at || Time.current).to_date
    fee = nil
    created = false
    transaction do
      member = Member.for_email!(email, name: name)
      enrollment = hub.member_enrollments.find_by(member: member)
      unless enrollment
        enrollment = hub.member_enrollments.create!(member: member, membership_type: "adherent",
                                                    joined_on: paid_on, structure: structure)
        created = true
      end
      link_contact!(member)

      starts_on = [ enrollment.paid_through&.+(1.day), paid_on ].compact.max
      fee = enrollment.membership_fees.create!(
        hub: hub, structure: enrollment.structure, starts_on: starts_on, ends_on: starts_on + 1.year - 1.day,
        amount_cents: payment.amount_cents, source: "paid_online", status: "paid",
        paid_at: payment.paid_at || Time.current
      )
      update!(status: "completed", completed_at: Time.current, member_enrollment: enrollment, membership_fee: fee)
      # Le Payment devient celui de la cotisation (voir l'en-tête). `update_columns` :
      # on est dans son propre after_save, un save déclencherait ses callbacks à nouveau.
      payment.update_columns(payable_type: "MembershipFee", payable_id: fee.id)
      payment.payable = fee
    end

    if created
      MembershipMailer.welcome_paid(fee).deliver_later
    else
      MembershipMailer.payment_confirmation(fee).deliver_later
    end
  end

  private

  # Lien CRM : si le hub connaît déjà cette personne (un contact au même e-mail),
  # on le rattache au membre — comme le fait l'opt-in Academy. On n'en crée pas.
  def link_contact!(member)
    # 2026-10-21 — la fiche peut porter une autre adresse de la même personne.
    contact = hub.contacts.people.where(member_id: nil).where("LOWER(contacts.email) IN (?)", member.all_emails | [ email ]).first
    contact&.update!(member: member)
  end
end
