# 2026-11-27 (Michael) — LE FORMULAIRE D'INSCRIPTION PUBLIQUE d'un événement.
#
# « Pour certains événements, on prend des inscriptions par formulaire public :
# chantiers participatifs, journées ouvertes aux bénévoles. » Un formulaire par
# événement, créé à la demande et ouvert ou fermé par `enabled`. Les quatre
# champs de base (prénom, nom, e-mail, téléphone) sont fixes ; le reste est
# libre, dans `fields`, inspiré de Tally : des blocs qu'on ajoute, réordonne,
# rend obligatoires, de quelques types simples. Pas de logique conditionnelle.
#
# Un champ personnalisé :
#   { "id" => "f_ab12cd", "kind" => "short_text", "label" => "…",
#     "help" => "…", "required" => true, "options" => ["…"] }
# L'`id` est stable : les réponses d'une inscription s'y rattachent, si bien
# que renommer ou déplacer un champ ne perd rien de ce qui a été répondu.
class EventRegistrationForm < ApplicationRecord
  KINDS = %w[short_text long_text single_choice multiple_choice dropdown checkbox number date].freeze
  CHOICE_KINDS = %w[single_choice multiple_choice dropdown].freeze
  PHONE_REQUIREMENTS = %w[hidden optional required].freeze
  MAX_FIELDS = 30

  belongs_to :schedule_entry
  has_many :registrations, -> { order(:created_at, :id) },
           class_name: "EventRegistration", dependent: :destroy, inverse_of: :form

  has_rich_text :description
  has_rich_text :thank_you_message
  # Les infos pratiques de l'e-mail de confirmation (quoi apporter, accès…).
  has_rich_text :practical_info

  has_secure_token :token, length: 24

  validates :phone_requirement, inclusion: { in: PHONE_REQUIREMENTS }
  validate :fields_are_well_formed

  # Les inscriptions qui comptent : celles qui ne se sont pas désinscrites.
  def active_registrations = registrations.where(cancelled_at: nil)

  def recording = schedule_entry.recording

  def display_title = title.presence || recording&.title.to_s

  # Ouvert au public : activé, événement ni annulé ni passé.
  def open?(now = Time.current)
    enabled? && !schedule_entry.cancelled? && !event_over?(now)
  end

  def event_over?(now = Time.current)
    finish = schedule_entry.ends_at || schedule_entry.starts_at
    finish.present? && finish < now
  end

  def closed_reason(now = Time.current)
    return :cancelled if schedule_entry.cancelled?
    return :over if event_over?(now)

    :disabled unless enabled?
  end

  def phone_shown? = phone_requirement != "hidden"
  def phone_required? = phone_requirement == "required"

  # Les adresses à coller dans Gmail : « a@x.be, b@y.be », sans doublon.
  def emails_for_copy = active_registrations.pluck(:email).map { |e| e.to_s.strip.downcase }.uniq.join(", ")

  def field(id) = fields.find { |f| f["id"] == id.to_s }

  # Remplace la liste des champs depuis l'éditeur. Chaque entrée garde son `id`
  # (ou en reçoit un neuf) ; l'ordre est celui de `position`.
  def assign_fields(raw)
    entries = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
    list = entries.values.sort_by { |f| f["position"].to_i }
    # Un id déjà pris dans la même liste en reçoit un neuf : deux champs qui
    # partageraient un id mêleraient leurs réponses.
    seen = Set.new
    self.fields = list.filter_map { |f| normalize_field(f) }.each do |field|
      field["id"] = self.class.new_field_id while seen.include?(field["id"])
      seen << field["id"]
    end
  end

  def self.new_field_id = "f_#{SecureRandom.alphanumeric(8).downcase}"

  private

  def normalize_field(f)
    f = f.to_h.stringify_keys
    return nil if f["_destroy"].to_s == "1"

    kind = KINDS.include?(f["kind"]) ? f["kind"] : "short_text"
    id = f["id"].to_s.match?(/\Af_[a-z0-9]{4,16}\z/) ? f["id"].to_s : self.class.new_field_id
    options = CHOICE_KINDS.include?(kind) ? f["options"].to_s.split(/\r?\n/).map(&:strip).reject(&:blank?).uniq : []
    {
      "id" => id,
      "kind" => kind,
      "label" => f["label"].to_s.strip.truncate(200),
      "help" => f["help"].to_s.strip.truncate(500),
      "required" => ActiveModel::Type::Boolean.new.cast(f["required"]) || false,
      "options" => options
    }
  end

  def fields_are_well_formed
    errors.add(:fields, :too_many, count: MAX_FIELDS) if fields.size > MAX_FIELDS
    fields.each do |f|
      errors.add(:fields, :label_missing) if f["label"].blank?
      errors.add(:fields, :options_missing, label: f["label"]) if CHOICE_KINDS.include?(f["kind"]) && f["options"].blank?
    end
  end
end
