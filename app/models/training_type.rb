# Phase 6b.2a — référentiel hub-scopé : un type d'activité de formation (nom,
# description, couleur d'affichage). Legacy `academy_training_type` → `TrainingType`.
# Patron Tag/Pole : donnée hub-scopée pure (belongs_to :hub + scope_regime :hub,
# ISC-204). PAS un recordable. La couleur (palette figée, comme l'ancienne app)
# sert au repérage visuel dans le planning Academio.
class TrainingType < ApplicationRecord
  # Palette figée reprise de l'ancienne app (academy/training_type.rb).
  COLORS = %w[
    #EF4444 #F97316 #F59E0B #EAB308
    #84CC16 #22C55E #14B8A6 #06B6D4
    #3B82F6 #6366F1 #8B5CF6 #A855F7
    #EC4899 #F43F5E #78716C #6B7280
  ].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204

  # Phase 6b.2 — activités (projets kind: academy) classées sous ce type. FK nullable ;
  # supprimer un type ne bloque pas : il se détache simplement des activités (nullify).
  has_many :projects, dependent: :nullify
  # Semisto Experience — un type qui porte des créneaux ne se supprime pas : on
  # retire d'abord ses dates (Academy › Experience).
  has_many :experience_slots, dependent: :restrict_with_error
  # 2026-10-28 — les débouchés Semos « visite » et les codes promo de leurs bons.
  has_many :semos_outlets, dependent: :restrict_with_error
  has_many :promo_codes, dependent: :restrict_with_error
  has_many :gift_voucher_kinds, dependent: :restrict_with_error
  # 2026-10-28 — le workflow du type (étapes → tâches, emails, événements).
  has_many :workflow_steps, -> { ordered }, dependent: :destroy
  # Notes internes de l'équipe sur ce type d'activité (2026-10-12) — l'éditeur
  # riche de partout (Lexxy). Jamais affichées au public.
  has_rich_text :notes

  attribute :color, :string, default: "#6B7280"

  validates :name, presence: true, uniqueness: { scope: :hub_id, case_sensitive: false }
  validates :color, inclusion: { in: COLORS }
  # La page publique de l'activité sur le site (retour terrain du 2026-10-05) :
  # le calendrier global y envoie tout le hub, qui n'a pas à ouvrir la
  # coordination pour savoir ce qu'est l'activité. Vide = pas de lien.
  normalizes :website_url, with: ->(url) { url.to_s.strip }
  validates :website_url, format: { with: %r{\Ahttps?://\S+\z}i }, allow_blank: true
  # Academy (2026-10-09) — la question libre posée au formulaire d'inscription
  # public de toutes les sessions de ce type (ex. « Quel est ton profil
  # professionnel, en 2 phrases ? »). Vide = pas de question.
  normalizes :registration_question, with: ->(q) { q.to_s.squish }
  validates :registration_question, length: { maximum: 250 }
  # Durcissement : les formateur·rices par défaut sont des contacts DU HUB du
  # type. Contrôlé à chaque écriture de la liste (écran v1, API, import),
  # jamais sur un type ancien qu'on enregistre sans y toucher.
  validate :trainers_of_the_hub, if: :will_save_change_to_trainer_ids?

  # ── Gabarit (parité legacy academy_training_types) ───────────────────────────
  # jsonb ⇒ tableaux. Normalisation à l'écriture pour un contenu propre.

  # Ids formateurs par défaut : CONTACTS du hub (2026-10-07), recopiés dans les
  # animateurs de la formation par `Project#apply_template!`.
  def trainer_ids = Array(self[:trainer_ids]).map(&:to_i)

  # Durcissement : les ids qui désignent encore un contact DU HUB, dans l'ordre.
  # Un contact supprimé (ou fusionné) laisse son id dans la liste : ce qu'on
  # recopie (gabarit) et ce qu'on sert à l'écran part de cette liste-ci.
  def trainer_ids_du_hub
    ids = trainer_ids
    return [] if ids.empty? || hub.nil?

    ids & hub.contacts.where(id: ids).pluck(:id)
  end

  def trainer_ids=(value)
    self[:trainer_ids] = Array(value).reject(&:blank?).map(&:to_i).uniq
  end

  # Catégories par défaut : [{ "label", "price_cents", "deposit_cents", "max_spots" }].
  def default_categories = Array(self[:default_categories]).map { |c| c.to_h.symbolize_keys }
  def default_packs      = Array(self[:default_packs]).map { |p| p.to_h.symbolize_keys }

  # Écriture depuis l'UI : une catégorie par ligne « Label | prix€ | acompte€ | places ».
  # Accepte aussi directement un tableau de hashes (import legacy).
  def default_categories=(value)
    self[:default_categories] = parse_rows(value) do |cells|
      { label: cells[0].to_s.strip,
        price_cents: euros_to_cents(cells[1]),
        deposit_cents: euros_to_cents(cells[2]),
        max_spots: cells[3].to_s.strip.presence&.to_i }.compact
    end
  end

  # Une ligne « Nom | prix€ | acompte€ » par pack.
  def default_packs=(value)
    self[:default_packs] = parse_rows(value) do |cells|
      { name: cells[0].to_s.strip,
        price_cents: euros_to_cents(cells[1]),
        deposit_cents: euros_to_cents(cells[2]) }.compact
    end
  end

  # Formateurs par défaut résolus (contacts du hub, triés par nom).
  def default_trainers = hub.contacts.where(id: trainer_ids).tries_par_nom_affiche

  # Rendu texte des structurés pour re-remplir le formulaire d'édition.
  def default_categories_text
    default_categories.map { |c| [ c[:label], cents_to_euros(c[:price_cents]), cents_to_euros(c[:deposit_cents]), c[:max_spots] ].map(&:to_s).join(" | ") }.join("\n")
  end

  def default_packs_text
    default_packs.map { |p| [ p[:name], cents_to_euros(p[:price_cents]), cents_to_euros(p[:deposit_cents]) ].map(&:to_s).join(" | ") }.join("\n")
  end

  private

  # Parse un bloc texte (ou passe-plat pour un tableau de hashes déjà structuré).
  def parse_rows(value)
    return Array(value).map { |h| h.to_h.symbolize_keys } unless value.is_a?(String)
    value.split(/\r?\n/).filter_map do |line|
      next if line.strip.blank?
      row = yield(line.split("|"))
      row[:label].present? || row[:name].present? ? row : nil
    end
  end

  def euros_to_cents(value)
    s = value.to_s.strip.tr(",", ".")
    return nil if s.blank?
    (s.to_f * 100).round
  end

  def cents_to_euros(cents)
    return nil if cents.nil?
    (cents.to_i / 100.0).then { |e| e == e.to_i ? e.to_i : e }
  end

  public

  # ── Emails automatiques du cycle de vie (activables par type) ────────────────
  # Modèle opt-out : une clé absente = email activé. Réglé par type d'activité.
  # #1077 — `deposit_reminder` : la relance d'un acompte laissé en attente, à J+7
  # puis J+21 après l'inscription. Activable par type d'activité comme les autres.
  # Échéancier (2026-10-20) — `installments` : les rappels d'échéance (J-7, J+3)
  # des inscriptions payées en plusieurs fois.
  EMAIL_KINDS = %w[confirmation deposit_reminder reminder balance installments feedback].freeze

  # Ce que l'écran (ligne inline + gabarit complet) et l'API laissent écrire — une
  # seule liste, deux portes. Les writers ci-dessus parsent les blocs texte.
  EDITABLE_ATTRIBUTES = [
    :name, :description, :notes, :color, :website_url, :experience,
    :registration_question, :registration_question_required,
    :default_categories, :default_packs,
    { trainer_ids: [], email_settings: EMAIL_KINDS }
  ].freeze

  # LE MODÈLE DE COÛTS (2026-11-04) — les coûts habituels d'une session de ce
  # type, qui pré-remplissent son calcul du prix (`PriceEstimate.for_session`).
  def save_cost_model!(attributes)
    estimate = PriceEstimate.from(attributes, vat_rate: PriceEstimate::DEFAULT_VAT)
    update!(cost_model: estimate.to_h)
    estimate
  end

  def email_enabled?(kind)
    v = email_settings[kind.to_s]
    v.nil? ? true : ActiveModel::Type::Boolean.new.cast(v)
  end

  # Assignation (formulaire de gabarit) : caste en booléens, fusionne, préserve les
  # clés non soumises (mise à jour partielle sûre).
  def email_settings=(value)
    raw = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value
    return super(value) unless raw.is_a?(Hash)
    casted = raw.each_with_object({}) { |(k, v), h| h[k.to_s] = ActiveModel::Type::Boolean.new.cast(v) }
    super((email_settings || {}).merge(casted))
  end

  private

  def trainers_of_the_hub
    # Seuls les ids AJOUTÉS sont contrôlés : un id resté d'un contact supprimé,
    # renvoyé tel quel par l'écran, ne bloque pas l'enregistrement.
    ids = trainer_ids - Array(attribute_in_database(:trainer_ids)).map(&:to_i)
    return if ids.empty?

    known = hub ? hub.contacts.where(id: ids).pluck(:id) : []
    return if (ids - known).empty?

    errors.add(:trainer_ids, :other_hub, message: I18n.t("errors.training_type.trainer_other_hub", default: "ne sont pas des contacts de ce hub"))
  end
end
