# 2026-11-27 (Michael) — UNE INSCRIPTION à un événement, venue du formulaire
# public (`EventRegistrationForm`). Prénom, nom, e-mail, téléphone, et les
# réponses aux champs personnalisés, rangées par `id` de champ.
#
# Le `token` est la clé de la personne : le lien de désinscription de ses
# e-mails le porte, sans compte ni mot de passe. Se désinscrire pose
# `cancelled_at` (on garde la trace), et libère l'adresse pour une nouvelle
# inscription.
class EventRegistration < ApplicationRecord
  EMAIL_FORMAT = /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/

  belongs_to :form, class_name: "EventRegistrationForm", foreign_key: :event_registration_form_id,
                    inverse_of: :registrations

  has_secure_token :token, length: 24

  normalizes :email, with: ->(e) { e.to_s.strip.downcase }
  normalizes :first_name, :last_name, :phone, with: ->(v) { v.to_s.strip.presence }

  validates :first_name, :last_name, presence: true, length: { maximum: 120 }
  validates :email, presence: true, format: { with: EMAIL_FORMAT }, length: { maximum: 200 }
  validates :phone, length: { maximum: 40 }
  validate :phone_when_required
  validate :answers_complete, on: :create
  validate :email_not_already_registered, on: :create

  scope :active, -> { where(cancelled_at: nil) }
  scope :cancelled, -> { where.not(cancelled_at: nil) }
  # Qui reçoit le remerciement : les présent·es ET les excusé·es (prévenu·es
  # d'un empêchement, maladie…), une seule fois chacun·e (Michael, 2026-11-28).
  scope :to_thank, -> { active.where(thanked_at: nil).where("checked_in_at IS NOT NULL OR excused_at IS NOT NULL") }

  ATTENDANCES = %w[present excused absent].freeze

  def full_name = [ first_name, last_name ].compact.join(" ")
  def cancelled? = cancelled_at.present?
  def checked_in? = checked_in_at.present?
  def excused? = excused_at.present?
  def thankable? = !cancelled? && (checked_in? || excused?) && thanked_at.nil?

  # La présence VOULUE : présent·e, excusé·e (absent·e mais a prévenu) ou
  # absent·e. Les deux premières s'excluent : pointer présent efface l'excuse.
  def attendance = checked_in? ? "present" : (excused? ? "excused" : "absent")

  def set_attendance!(status)
    status = status.to_s
    raise ArgumentError, "attendance: #{status}" unless ATTENDANCES.include?(status)

    update!(checked_in_at: status == "present" ? (checked_in_at || Time.current) : nil,
            excused_at: status == "excused" ? (excused_at || Time.current) : nil)
  end

  def cancel!
    update!(cancelled_at: Time.current) unless cancelled?
  end

  # Pose les réponses depuis le formulaire public : seuls les champs connus,
  # nettoyés selon leur type.
  def assign_answers(raw)
    raw = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : (raw || {}).to_h
    self.answers = form.fields.each_with_object({}) do |f, acc|
      valeur = clean_answer(f, raw[f["id"]])
      acc[f["id"]] = valeur unless valeur.blank? || valeur == false
    end
  end

  # La réponse lisible d'un champ (pour la liste, l'export, l'e-mail).
  def answer_text(field)
    v = answers[field["id"]]
    case field["kind"]
    when "checkbox" then v ? I18n.t("event_registrations.answer_yes") : ""
    when "multiple_choice" then Array(v).join(", ")
    when "date" then (Date.iso8601(v.to_s) rescue nil)&.then { |d| I18n.l(d, format: :long) } || v.to_s
    else v.to_s
    end
  end

  private

  def clean_answer(field, value)
    case field["kind"]
    when "checkbox" then ActiveModel::Type::Boolean.new.cast(value) || false
    when "multiple_choice" then Array(value).map(&:to_s) & field["options"]
    when "single_choice", "dropdown" then field["options"].include?(value.to_s) ? value.to_s : nil
    when "number" then value.to_s.strip.tr(",", ".").then { |s| s.match?(/\A-?\d+(\.\d+)?\z/) ? s : nil }
    when "date" then (Date.iso8601(value.to_s).iso8601 rescue nil)
    when "long_text" then value.to_s.strip.truncate(5000).presence
    else value.to_s.strip.truncate(500).presence
    end
  end

  def phone_when_required
    errors.add(:phone, :blank) if form&.phone_required? && phone.blank?
  end

  def answers_complete
    return unless form

    form.fields.each do |f|
      next unless f["required"]

      v = answers[f["id"]]
      errors.add(:base, :answer_required, label: f["label"]) if v.blank? || v == false
    end
  end

  def email_not_already_registered
    return unless form && email.present?

    errors.add(:email, :already_registered) if form.active_registrations.where("lower(email) = ?", email).exists?
  end
end
